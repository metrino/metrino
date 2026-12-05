# Metrino Deploy Template Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `metrino/metrino-deploy`, a GitHub template repo that installs Metrino through an interactive
script and a manual Deploy workflow, plus the small chart change and docs it needs in `metrino`.

**Architecture:** The template only consumes the published chart. `install.sh` is a thin interactive flow
over a function library (`scripts/install-lib.sh`), so every step is testable with stubbed `kubectl`, `helm`
and `gh`. Settings that more than one tool reads (app name, namespace, chart version, hostnames) live on
lines marked `# install.sh: <key>` in `values.yaml` and the Deploy workflow, read and written by one pair of
functions.

**Tech Stack:** bash, Helm 3, kubectl, GitHub Actions, OPA (Rego), bats-core, shellcheck, actionlint, kind
(for the end-to-end check). Tools not installed locally run through docker: `bats/bats`,
`koalaman/shellcheck`, `rhysd/actionlint`, `openpolicyagent/opa`, `mikefarah/yq`.

**Spec:** `.agents/specs/2026-12-04-deploy-template-design.md`

## Global Constraints

- Chart: `oci://ghcr.io/metrino/metrino/charts/metrino`, pinned by `METRINO_VERSION` in the Deploy workflow.
- Docs links: `https://metrino.github.io/metrino/deployment.html#<anchor>`.
- Template repo: `https://github.com/metrino/metrino-deploy`.
- The Deploy workflow is `workflow_dispatch` only. Never `push` or `pull_request`.
- The connector image workflow lives at `templates/build-connector-image.yaml`, never in `.github/workflows/`.
- No secret in git or CI logs. Secret values go to `kubectl` on stdin or from a file, never as a command-line
  argument where possible (`ps` shows arguments).
- Wording is generic: no school district, mentor or VT Discovery names. Explain Kubernetes terms at first use.
  Docs in `metrino` keep the user's casual second-person style.
- The coordinator lists (`trino.initContainers.coordinator`, `trino.coordinator.additionalVolumes`,
  `trino.coordinator.additionalVolumeMounts`) in any values file must repeat the chart's entries exactly.
- Everything pinned: Helm, OPA, yq, bats and every GitHub Action version.
- Re-running `install.sh` after a completed install prints exactly:
  `Metrino is already installed as <app> in namespace <namespace>.` and
  `To change its settings, edit values.yaml and run the Deploy workflow from the Actions tab.` then exits 0.

## Review Focus

1. **The cluster's API isn't reachable from GitHub's runners** (a private endpoint, or kind on localhost).
   Expected: the Deploy workflow fails within about 30 seconds with a message naming the address and
   pointing at the self-hosted runner option, not a ten-minute Helm timeout. (Task 7)
2. **The person's kubeconfig uses a cloud login plugin** (`exec:` entries, as EKS, GKE and AKS do).
   Expected: the CI kubeconfig `install.sh` builds uses only the service account token and embedded CA, with no
   `exec:` and no file paths, so it works on a runner without cloud CLIs. (Task 5)
3. **`install.sh` stops partway** (Ctrl-C, a failed `kubectl`). Expected: the install marker isn't written,
   and re-running continues, skipping what already exists. (Task 6)
4. **Someone edited away a marker line** in `values.yaml` or the Deploy workflow. Expected: the script fails
   naming the file and the missing `# install.sh: <key>` line, before changing the cluster. (Tasks 4, 6)
5. **The service account token isn't filled in yet** right after `deploy/ci-access.yaml` is applied (the
   token controller is asynchronous). Expected: the script waits up to 30 seconds, then fails with a clear
   message rather than writing an empty token. (Task 5)

---

## Part A: metrino

Work in `metrino` on a new branch `feat/package-opa-tests`, based on `feat/metabase-key-file`, so a locally
packaged chart has password auth, the key-file change and the tests. Later tasks use that package as
`$METRINO_CHART`.

### Task 1: Package the OPA policy tests with the chart

**Files:**
- Modify: `helm/.helmignore` (remove the `opa/tests/` line, and update the comment above it)

**Interfaces:**
- Produces: a chart package whose `metrino/opa/tests/helpers.rego` exists. Later tasks build it with
  `helm package ./helm -d <dir>` and refer to the `.tgz` as `$METRINO_CHART`.

- [ ] **Step 1: Show the tests are missing today**

Run: `helm package ./helm -d /tmp/pkg && tar -tzf /tmp/pkg/metrino-*.tgz | grep opa/`
Expected: only `metrino/opa/policy.rego`.

- [ ] **Step 2: Remove `opa/tests/` from `helm/.helmignore`**

Keep `opa-web/tests/` excluded. The comment says the policy tests ship so deployments can test their rules
against the exact policy they install, and that `opa-configmap.tpl` only loads `opa/*.rego`.

- [ ] **Step 3: Verify the package and that the ConfigMap didn't change**

Run: `helm package ./helm -d /tmp/pkg2 && tar -tzf /tmp/pkg2/metrino-*.tgz | grep opa/`
Expected: `policy.rego` plus the four files in `opa/tests/`.

Run: `helm template t ./helm --set trino.identityImage.tag=t | grep -c '_test.rego\|helpers.rego'`
Expected: `0`.

- [ ] **Step 4: Commit**

```bash
git add helm/.helmignore
git commit -m "Package the OPA policy tests with the chart"
```

## Part B: the template repo

Create it as a new local repo at `../metrino-deploy`, next to `metrino`. Don't create the GitHub repo until
Task 12.

Each test task runs bats through docker:
`docker run --rm -v "$PWD:/code" -w /code bats/bats:1.11.0 tests`.

### Task 2: Repo skeleton and the values lists check

**Files:**
- Create: `.gitignore`, `CLAUDE.md` (one line: `@AGENTS.md`), `scripts/check-values-lists.sh`,
  `tests/check-values-lists.bats`, `tests/fixtures/chart-values.yaml`, `tests/fixtures/good-values.yaml`,
  `tests/fixtures/drifted-values.yaml`

**Interfaces:**
- Produces: `scripts/check-values-lists.sh CHART_VALUES FILE...`. Exits 1 and prints
  `<file>: the <name> entry in <list> is missing or differs from the chart's values.yaml` for each problem.
  Needs `yq`.

- [ ] **Step 1: Write the failing tests**

Fixtures:
- `chart-values.yaml`: a `trino.coordinator.additionalVolumes` list with `trino-groups` and
  `metabase-api-key` entries.
- `good-values.yaml`: repeats both entries, in a different key order, plus one of its own.
- `drifted-values.yaml`: drops `metabase-api-key`.

```bash
@test "passes when the lists repeat the chart's entries" {
  run scripts/check-values-lists.sh tests/fixtures/chart-values.yaml tests/fixtures/good-values.yaml
  [ "$status" -eq 0 ]
}
@test "names the missing entry" {
  run scripts/check-values-lists.sh tests/fixtures/chart-values.yaml tests/fixtures/drifted-values.yaml
  [ "$status" -eq 1 ]
  [[ "$output" == *"the metabase-api-key entry in .trino.coordinator.additionalVolumes is missing or differs"* ]]
}
@test "a file that doesn't set the lists passes" {
  run scripts/check-values-lists.sh tests/fixtures/chart-values.yaml /dev/null
  [ "$status" -eq 0 ]
}
```

- [ ] **Step 2: Run the tests and confirm they fail** (the script doesn't exist yet)

- [ ] **Step 3: Port the script**

Port vt-cs-capstone's `deploy/check-values-lists.sh` unchanged in logic. Document `yq` and the list names in
its header. The bats image has no `yq`, so the tests run it through a `yq` shim in `tests/helpers.bash` that
calls `docker run mikefarah/yq:4.44.3`, or use an image that has both. Pick one and note it in the header.

`.gitignore`: `*.kubeconfig`, `kubeconfig*`, `*.key`, `*.pem`, `*.crt`, `password.db`, `.env`.

- [ ] **Step 4: Run the tests and confirm they pass**

- [ ] **Step 5: Commit** (`git init` first): "Add the values lists check"

### Task 3: Settings, access rules and their tests

**Files:**
- Create: `values.yaml`, `rules/rules.rego`, `rules/rules_test.rego`, `justfile`

**Interfaces:**
- Produces:
  - Marker lines in `values.yaml`, exactly these keys: `metabase-ingress-enabled`, `metabase-host`,
    `web-enabled`, `web-host`, `metabase-link-url`. Form: `  host: ""  # install.sh: metabase-host`.
  - justfile recipes `test`, `template`, `upgrade`, `install`, `rotate-api-key key`, `renew-tls`.
  - `METRINO_CHART` env var: overrides the chart reference, as a local `.tgz` path or the OCI ref.
    Defaults to `oci://ghcr.io/metrino/metrino/charts/metrino` with `--version` from the workflow.
- Consumes: `read_marked` from Task 4 for the app name, namespace and version. Until Task 4 lands, the
  recipes that need it fail. Order Tasks 3 and 4 so `just test` is last verified after Task 4.

- [ ] **Step 1: Write the failing rules test** in `rules/rules_test.rego`, using `package trino_test` and the
  chart's helpers (`admin`, `analyst`, `can_select`, `table`):

```rego
test_admins_read_everything if {
	can_select(admin, table("any_catalog", "any_schema", "any_table"))
}
test_other_groups_read_nothing_by_default if {
	not can_select(analyst, table("any_catalog", "any_schema", "any_table"))
}
```

- [ ] **Step 2: Run it without the rules file and confirm it fails**

Run: `tar -xzf "$METRINO_CHART" -C /tmp/chart && docker run --rm -v /tmp/chart/metrino/opa:/policy:ro -v "$PWD/rules:/rules:ro" openpolicyagent/opa:1.21.2-static test /policy /rules`
Expected: FAIL, because `data.trino.rules` isn't defined.

- [ ] **Step 3: Write `rules/rules.rego`, `values.yaml` and the `justfile`**

`rules.rego`: `package trino`, `rules := {}`. The header comment explains the format, adapted from metrino's
`opa/rules.rego`, with a commented example (`"my_catalog": ["Analysts"]`). It says to update
`rules_test.rego` with each change.

`values.yaml`:
- ingress and web with the marker lines
- `prometheus.enabled: false`
- no sample connectors
- a commented example catalog whose password comes from a Secret (`${ENV:...}` with `trino.envFrom`). The
  comment warns that `envFrom` is also a list the chart sets (`trino-internal-secret`), so it must be
  repeated.
- every comment explains its setting in plain words

`justfile` recipe `test`: runs `check-values-lists.sh` (against the chart's `values.yaml`, for `values.yaml`
and `examples/*.yaml`), then `helm template` with `values.yaml` and the rules, then `opa test` as in Step 2.
Each tool runs in docker when it isn't installed.

- [ ] **Step 4: Run `just test` with `METRINO_CHART` pointing at Task 1's package, and confirm it passes**

- [ ] **Step 5: Commit:** "Add settings, access rules and their tests"

### Task 4: install-lib.sh, settings markers and validation

**Files:**
- Create: `scripts/install-lib.sh`, `tests/install-lib.bats`, `tests/helpers.bash`

**Interfaces:**
- Produces, in `scripts/install-lib.sh` (sourced, never run):
  - `read_marked FILE KEY`: prints the value on the line ending `# install.sh: KEY`, with surrounding quotes
    removed. If the line is missing, exits 1 with `FILE has no "# install.sh: KEY" line`.
  - `set_marked FILE KEY VALUE`: replaces that line's value with `VALUE` as-is, so callers quote strings
    (`'"metrino"'`) and pass booleans bare. Same error when the line is missing. Leaves everything else in the
    file unchanged.
  - `valid_app_name NAME`: returns 0 when NAME matches `^[a-z]([-a-z0-9]*[a-z0-9])?$` and is at most 40
    characters, which keeps `<app>-prometheus-pushgateway` within 63.
  - `trino_host APP`: prints `trino` when APP is `trino`, else `<app>-trino`.
  - `installed_names WORKFLOW`: prints `<release> <namespace>` when both markers are non-empty, nothing
    otherwise.
  - `DOCS_URL=https://metrino.github.io/metrino/deployment.html`

- [ ] **Step 1: Write the failing tests**

```bash
@test "reads and writes a marked value, leaving the rest of the file alone" {
  printf 'a: 1\nhost: ""  # install.sh: metabase-host\nb: 2\n' > "$BATS_TEST_TMPDIR/v.yaml"
  set_marked "$BATS_TEST_TMPDIR/v.yaml" metabase-host '"m.example.org"'
  run read_marked "$BATS_TEST_TMPDIR/v.yaml" metabase-host
  [ "$output" = "m.example.org" ]
  [ "$(sed -n 1p "$BATS_TEST_TMPDIR/v.yaml")" = "a: 1" ]
  [ "$(sed -n 3p "$BATS_TEST_TMPDIR/v.yaml")" = "b: 2" ]
}
@test "a missing marker names the file and key" {
  echo 'a: 1' > "$BATS_TEST_TMPDIR/v.yaml"
  run set_marked "$BATS_TEST_TMPDIR/v.yaml" web-host '"x"'
  [ "$status" -eq 1 ]
  [[ "$output" == *'has no "# install.sh: web-host" line'* ]]
}
@test "app names" {
  valid_app_name metrino
  valid_app_name my-app-2
  ! valid_app_name My-App
  ! valid_app_name -bad
  ! valid_app_name "$(printf 'a%.0s' {1..41})"
}
@test "trino host" {
  [ "$(trino_host trino)" = trino ]
  [ "$(trino_host metrino)" = metrino-trino ]
}
@test "installed only when both names are set" {
  printf 'RELEASE_NAME: ""  # install.sh: release-name\nNAMESPACE: "ns"  # install.sh: namespace\n' > "$BATS_TEST_TMPDIR/w.yaml"
  [ -z "$(installed_names "$BATS_TEST_TMPDIR/w.yaml")" ]
  set_marked "$BATS_TEST_TMPDIR/w.yaml" release-name '"app"'
  [ "$(installed_names "$BATS_TEST_TMPDIR/w.yaml")" = "app ns" ]
}
```

- [ ] **Step 2: Run the tests and confirm they fail**

- [ ] **Step 3: Implement the functions** with `sed` and `grep` only, so there's no `yq` dependency. Run
  shellcheck on the file.

- [ ] **Step 4: Run the tests and shellcheck, and confirm both pass**

- [ ] **Step 5: Commit:** "Add the install script's settings helpers"

### Task 5: install-lib.sh, cluster steps

**Files:**
- Modify: `scripts/install-lib.sh`
- Create: `deploy/ci-access.yaml`, `tests/install-cluster.bats`
- Modify: `tests/helpers.bash`. Add `stub CMD` and `stub_output CMD ARGS-PATTERN OUTPUT`. Each writes a fake
  command to `$BATS_TEST_TMPDIR/bin` (first on `PATH`) that appends `CMD $*` to `$BATS_TEST_TMPDIR/calls`.
  The fake prints the canned output for matching arguments. `stub_fail CMD ARGS-PATTERN` makes those
  arguments exit 1.

**Interfaces:**
- Consumes: `trino_host` (Task 4).
- Produces:
  - `check_tools`: prints `  ✓ <tool>` or `  ✗ <tool>: <install link>` for kubectl, helm, openssl and
    htpasswd. htpasswd's line names `apache2-utils` (Debian/Ubuntu) and `httpd-tools` (Fedora/RHEL). gh is
    optional: `  ✓ gh (signed in as <user>)`, or a `-` line saying it's optional. Returns 1 if a required tool
    is missing.
  - `show_cluster`: prints the `Context:`, `Address:` and `Version:` lines and the runners warning, exactly as
    in the spec's example. Returns 1, after a line pointing at `$DOCS_URL#getting-a-kubeconfig`, when
    `kubectl version` fails.
  - `secret_exists NS NAME`
  - `create_trino_secrets NS APP`: creates `trino-password`, `trino-internal-secret` and `trino-tls` with the
    spec's commands, each skipped with `  ✓ <name> (already exists)` when present. Passwords go to `kubectl`
    via files in a `mktemp -d` directory that is removed on exit, not `--from-literal`.
  - `create_web_secret NS CLIENT_ID`: reads the client secret from stdin. Same skip behaviour.
  - `create_ci_access NS`: applies `deploy/ci-access.yaml` with its namespace set to NS.
  - `ci_kubeconfig NS`: prints a kubeconfig with one cluster (server and `certificate-authority-data` from
    `kubectl config view --minify --flatten`), one user (the `github-deployer-token` token), and namespace NS.
    Polls the token up to 30 times, one second apart. When it's still empty, exits 1 with
    `The github-deployer token wasn't created after 30 seconds`.
  - `store_kubeconfig_secret FILE`: `gh secret set KUBECONFIG < FILE`.

- [ ] **Step 1: Write the failing tests**, with stubs. Cover:
  - `check_tools` with htpasswd missing: status 1, a line containing `apache2-utils`.
  - `show_cluster` when `kubectl version` fails: status 1, output contains `#getting-a-kubeconfig`.
  - `create_trino_secrets ns app` when `trino-password` exists: no `create secret generic trino-password` in
    `calls`, an `already exists` line, and the other two created.
  - No call in `calls` contains a password: grep `calls` for the generated values, which the stubbed
    `openssl rand` returns as `PASSWORDVALUE`.
  - The trino-tls certificate's subjectAltName includes `DNS:app-trino.ns.svc.cluster.local`. Check the
    `openssl req` call's arguments.
  - `ci_kubeconfig ns`: the stubbed `kubectl config view` returns a config with an `exec:` user. The output
    contains `token: TOKENVALUE` and `certificate-authority-data`, and contains neither `exec:` nor
    `certificate-authority:`.
  - `ci_kubeconfig ns` when the token stays empty: status 1 with the 30-second message. Shorten the wait in
    tests with `CI_TOKEN_TRIES=2`.

- [ ] **Step 2: Run the tests and confirm they fail**

- [ ] **Step 3: Implement the functions and `deploy/ci-access.yaml`**. The YAML is ServiceAccount
  `github-deployer`, a RoleBinding to ClusterRole `edit`, and a Secret `github-deployer-token` of type
  `kubernetes.io/service-account-token`. A header comment explains what it grants and that the passwordless
  login migration replaces it.

- [ ] **Step 4: Run the tests and shellcheck, and confirm both pass**

- [ ] **Step 5: Commit:** "Add the install script's cluster steps"

### Task 6: install.sh, the interactive flow

**Files:**
- Create: `install.sh` (executable), `tests/install.bats`

**Interfaces:**
- Consumes: everything in `scripts/install-lib.sh` (Tasks 4 and 5); the marker keys from Tasks 3 and 7.
- Produces: `./install.sh`, which reads answers from stdin, so tests and the end-to-end check can pipe
  them in. Its output follows the spec's example run line for line, apart from the cluster values.

- [ ] **Step 1: Write the failing tests**, with stubs, piping answers:
  - **Already installed:** the workflow has both names set. Output is exactly the two Global Constraints
    lines, status 0, and `calls` is empty: no tool was run.
  - **Defaults:** answers are blank lines, a Metabase host, and `n` for the web frontend. The namespace is
    `metrino`, and `release-name` and `namespace` in the workflow are `metrino`. `metabase-host` is set and
    `metabase-ingress-enabled` is `true`.
  - **Declining "Install Metrino on this cluster?"** exits 0 with no `create` call.
  - **Declining "Go ahead?"** exits 0 with no `create` call, and the workflow markers are unchanged.
  - **Invalid app name** (`My_App`): explains the rule and asks again.
  - **Blank Metabase address:** `metabase-ingress-enabled` stays `false`, and the output shows the
    `kubectl port-forward` command for reaching Metabase.
  - **Namespace already exists with resources in it** (stub `kubectl get all -n metrino` returning a pod):
    warns and asks to confirm. Declining exits 0 with no `create` call.
  - **Web frontend:** output contains `https://metrino.example.org/oauth2/callback` and
    `$DOCS_URL#create-the-web-frontend-s-secret`. `create_web_secret` gets the client secret on stdin, and
    the secret never appears in output or `calls`. `web-enabled` is `true`, `metabase-link-url` is
    `"https://<metabase-host>"`.
  - **A create step fails** (`stub_fail kubectl "create secret generic trino-tls"`): non-zero exit, and the
    workflow markers are still empty.
  - **A marker line missing** from `values.yaml`: fails naming it, before any `create` call.
  - **gh absent:** the kubeconfig is printed once, under a warning and the GitHub settings path
    (`Settings > Secrets and variables > Actions > New repository secret`, name `KUBECONFIG`).

- [ ] **Step 2: Run the tests and confirm they fail**

- [ ] **Step 3: Implement `install.sh`**
  - Starts with `set -euo pipefail`, then sources the lib relative to its own path.
  - The flow order is the spec's: installed check, tools, cluster, questions, summary, creates, `values.yaml`,
    kubeconfig, workflow markers, next steps.
  - Hidden input uses `read -rs`.
  - It checks every marker before the summary.
  - The installed check reads only the workflow file, before anything else.

- [ ] **Step 4: Run all bats tests and shellcheck, and confirm they pass**

- [ ] **Step 5: Commit:** "Add the interactive install script"

### Task 7: The Deploy and check workflows

**Files:**
- Create: `.github/workflows/deploy.yaml`, `.github/workflows/check.yaml`, `scripts/require-reachable.sh`,
  `tests/require-reachable.bats`

**Interfaces:**
- Produces: the workflow `env:` markers `release-name`, `namespace` and `metrino-version`, formatted as
  `  RELEASE_NAME: ""  # install.sh: release-name`. Also `scripts/require-reachable.sh`, which exits 1 with
  `Can't reach the cluster at <server> from this runner. If its API is private, use a self-hosted runner (see the comment in deploy.yaml).`
  when `kubectl version --request-timeout=20s` fails.
- Consumes: `read_marked` (Task 4), and `just test`'s steps (Task 3) for `check.yaml`.

- [ ] **Step 1: Write the failing test** for `require-reachable.sh`, with `kubectl version` stubbed to fail.
  Assert the message and status 1.

- [ ] **Step 2: Run it and confirm it fails**

- [ ] **Step 3: Write the script and both workflows**

`deploy.yaml`, per the spec's section:
- `workflow_dispatch` only. A commented example of adding `push` to `main`.
- The `env:` markers.
- An early step that fails naming whichever of `RELEASE_NAME`, `NAMESPACE` or `secrets.KUBECONFIG` is empty,
  and pointing at `install.sh`.
- The kubeconfig is written to `$RUNNER_TEMP` with `umask 077`, then `require-reachable.sh`, then the
  `helm upgrade --install ... --wait --timeout 10m` from the spec.
- `concurrency`, and `permissions: contents: read`.
- A commented-out `environment: production` line, with the paid-plan note.
- The migration comment block, with the three providers' actions as listed in the spec.

`check.yaml`:
- `pull_request` and `push`.
- Job `check`: pinned Helm and the `just test` steps. It reads `METRINO_VERSION` with `read_marked`.
- Job `template-tests`, with `if: github.repository == 'metrino/metrino-deploy'`: bats, shellcheck on
  `install.sh` and `scripts/`, and actionlint on `.github/workflows/` and `templates/`.

- [ ] **Step 4: Run the test, then actionlint** (`docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:1.7.7`)

Expected: both pass.

- [ ] **Step 5: Commit:** "Add the Deploy and check workflows"

### Task 8: Connector image, example values and the inert workflow

**Files:**
- Create: `connectors/example/Dockerfile`, `connectors/example/README.md`, `examples/connector-values.yaml`,
  `templates/build-connector-image.yaml`

**Interfaces:**
- Consumes: `check-values-lists.sh` (Task 2), which `just test` already runs on `examples/*.yaml`.
- Produces: an image that copies `/plugin/.` into `/target` and exits 0.

- [ ] **Step 1: Write the failing check**

Run: `docker build -t connector-test connectors/example && docker run --rm -v "$PWD/out:/target" connector-test && ls out`
Expected: FAIL (no Dockerfile).

- [ ] **Step 2: Write the Dockerfile**
  - Example connector: the openapi plugin, `v2.1`.
  - The zip is downloaded and checked against its sha256 in a build stage, then unpacked to `/plugin` on a
    small base image. It runs as non-root, and `CMD` copies the files.
  - The header comment, in plain words: this runs beside Trino as an init container (the "sidecar" that
    installs a connector before Trino starts). Downloading the plugin at startup, as in vt-cs-capstone's
    openapi example, is usually simpler. This image is for clusters without internet access, or to bake the
    plugin in.

- [ ] **Step 3: Write `examples/connector-values.yaml`**
  - The init container on the coordinator and on workers, with an `emptyDir` mounted at
    `/usr/lib/trino/plugin/openapi`, and `trino.imagePullSecrets` with a `ghcr-pull` example.
  - The coordinator lists repeat the chart's entries, copied from the chart package's `values.yaml` (the
    key-file version), with the "Helm replaces lists" warning.

- [ ] **Step 4: Write `templates/build-connector-image.yaml`**
  - Builds each `connectors/*/` and pushes `ghcr.io/<owner>/<dir>:<short-sha>`, with `packages: write`.
  - It has a `workflow_dispatch` trigger so actionlint can check it. That's harmless, because GitHub only runs
    files in `.github/workflows/`.
  - The header says: move it to `.github/workflows/` to use it, and optionally add `push` with
    `paths: connectors/**`. It also gives the `kubectl create secret docker-registry ghcr-pull ...` command
    for the private package.

- [ ] **Step 5: Run the check, then `just test` and actionlint on `templates/`**

Expected: `out/` holds the plugin's jar files, `just test` passes (the example's lists match the chart), and
actionlint is clean.

- [ ] **Step 6: Commit:** "Add the optional connector image"

### Task 9: AGENTS.md and README.md

**Files:**
- Create: `AGENTS.md`, `README.md`

**Interfaces:**
- Consumes: file names, recipe names and marker keys from Tasks 2–8, and the docs anchors from Task 11
  (`#getting-a-kubeconfig`, `#create-the-metabase-api-key`, `#create-the-web-frontend-s-secret`).

- [ ] **Step 1: Write `AGENTS.md`**, with the sections from the spec's `AGENTS.md` part, in order:
  - What Metrino is
  - What this repo is, with each file
  - First-time setup checklist
  - How deploys work
  - Rules for agents
  - Moving to passwordless login, with the AWS, Google Cloud and Azure pointers matching `deploy.yaml`'s
    comment
  - Keeping up to date (`METRINO_VERSION`, and Renovate as an option)

- [ ] **Step 2: Write `README.md`**, with the spec's sections: features, quick start (five steps),
  requirements with the three kubeconfig links from `metrino`'s `docs/deployment.md`, try agentic
  development, and links to Metrino's docs.

- [ ] **Step 3: Check them**
  - Every file, recipe and workflow name they mention exists: grep each against the tree.
  - Every link returns 200: `curl -sL -o /dev/null -w '%{http_code}'`. The docs anchors only work after
    Task 11 is published, so check those against a local `npm run docs:build`.
  - `grep -inE 'district|discovery|vt '` finds nothing.

- [ ] **Step 4: Commit:** "Add the README and agent instructions"

### Task 10: End-to-end check on kind

No new files. This proves the pieces work together, and captures the real output for the docs.

- [ ] **Step 1: Create a kind cluster with its own kubeconfig**: `kind create cluster --name deploy-e2e --kubeconfig /tmp/e2e-kc`

- [ ] **Step 2: Run the install script with piped answers**, in a scratch copy of the repo, with `gh`
  hidden from `PATH`:
  `printf '\n\n\nmetabase.example.org\nn\n\n' | KUBECONFIG=/tmp/e2e-kc ./install.sh | tee /tmp/install-output.txt`
  Expected: exit 0, the steps in the spec's order, and the workflow markers set to `metrino`.

- [ ] **Step 3: Run it again**

Expected: exactly the two "already installed" lines.

- [ ] **Step 4: Deploy as the workflow would**, using the CI kubeconfig the script printed (not the admin
  one) with `METRINO_CHART` set to Task 1's package: `KUBECONFIG=<ci-kubeconfig> just upgrade`. Then
  `kubectl get pods -n metrino`.

Expected: the upgrade succeeds with only `edit` rights, and every pod reaches `Running`.

- [ ] **Step 5: Create the Metabase API key Secret with a dummy value.** Check that the group sync's log
  changes from the missing-key error within about two minutes, without a restart.

- [ ] **Step 6: Delete the cluster.** Keep `/tmp/install-output.txt` for Task 11. If anything failed, fix it
  in the owning task's files, with a test, and commit there.

## Part C: metrino docs, then publishing

### Task 11: Recommend the template in metrino's docs

Work in `metrino` on the user's docs branch (`agents-design-docs`), where `docs/deployment.md` is. The user
asked for this, which overrides `AGENTS.md`'s rule about agents writing docs sections.

**Files:**
- Modify: `docs/deployment.md`; `docs/getting-started.md` and `docs/index.md` only if they point people at
  deploying

**Interfaces:**
- Consumes: Task 10's `/tmp/install-output.txt`, and the template's URL.
- Produces: the anchors Task 9 links to: `#using-the-deploy-template-recommended`, `#getting-a-kubeconfig`,
  `#create-the-metabase-api-key` and `#create-the-web-frontend-s-secret`.

- [ ] **Step 1: Restructure `docs/deployment.md`** per the spec's "Changes to metrino's docs":
  - Add a GitHub account to Prerequisites.
  - New `## Using the deploy template (recommended)`, with `### Create your repo`, `### Run the install script`
    and `### Deploy`.
  - Rename `## Installation` to `## Manual installation`.
  - In After Installing, add the `METRINO_VERSION` upgrade sentence for template users.
  - The example run is the spec's example, checked against Task 10's real output: same lines and order, with
    example values (`metabase.example.org`, `203.0.113.10`).

- [ ] **Step 2: Check `getting-started.md` and `index.md`**, and change only links or a sentence if they
  point at deploying.

- [ ] **Step 3: Build the docs**

Run: `npm run docs:build`, then grep `docs/.vitepress/dist/deployment.html` for the four anchors above.
Expected: the build passes and every anchor exists.

- [ ] **Step 4: Show the user the changed sections before committing.** The docs are human-written, so they
  approve the wording. Then commit: "Recommend the deploy template in the deployment docs".

### Task 12: Publish the template (needs the user's go-ahead at each step)

- [ ] **Step 1: Ask the user to confirm creating the public repo `metrino/metrino-deploy`.** Then:
  `gh repo create metrino/metrino-deploy --public --source ../metrino-deploy --push`.
- [ ] **Step 2: Ask before marking it a template:** `gh repo edit metrino/metrino-deploy --template`.
- [ ] **Step 3: Confirm `check.yaml`'s `template-tests` job passes on GitHub.** Also confirm the Deploy
  workflow, run from the Actions tab in the template itself, stops at the "run install.sh first" check.
- [ ] **Step 4: After metrino releases a chart with Tasks 1, password auth and the key-file change,** set
  `METRINO_VERSION` to that version. Run the check workflow against the published chart, without
  `METRINO_CHART`, and commit.
- [ ] **Step 5: Tell the user about the follow-up:** vt-cs-capstone's `deploy/discovery-values.yaml` and
  `deploy/examples/openapi-plugin-values.yaml` need the key-file version of the `metabase-sync` entry once
  that chart release is out.
