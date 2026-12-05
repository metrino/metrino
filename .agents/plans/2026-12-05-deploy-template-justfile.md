# Deploy Template: Justfile Setup and Cloud Login Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the template's interactive `install.sh` with names at the top of the justfile and run-once setup
recipes, and make CI's login the person's own choice of their cloud provider's standard actions.

**Architecture:** The justfile holds `app`, `namespace` and `metrino_version`; every recipe and the Deploy workflow
(which runs `just deploy`) read them, so there's one place for each. The Secret-creating code moves from
`scripts/install-lib.sh` into `scripts/setup-lib.sh`, one function per setup recipe, each skipping what exists.
The Deploy workflow ships with a login step that fails, linking to docs listing each provider's actions.

**Tech Stack:** bash, just (works with 1.21, Ubuntu's package; no `[group]`), Helm, kubectl, GitHub Actions, bats, shellcheck, actionlint, kind.

**Spec:** `.agents/specs/2026-12-05-deploy-template-justfile-design.md` (revises
`.agents/specs/2026-12-04-deploy-template-design.md`, which stands where not replaced).

Work in `../metrino-deploy` (on top of its existing commits) for Tasks 1–6, and in `metrino` on
`agents-design-docs` for Task 7. This plan supersedes Tasks 11–12 of `.agents/plans/2026-12-04-deploy-template.md`.
Run tests with `tests/run.sh`; check with `just test` using `METRINO_CHART=$PWD/.cache/local/metrino-0.0.0.tgz`.

## Global Constraints

- Names live only at the top of the justfile: `app := "metrino"`, `namespace := "metrino"`, `metrino_version := "0.1.0"`
  (the pin stays until metrino releases the chart changes; open item).
- Setup recipes' comments (shown by `just --list`) start `[setup, run once]`. No `[group]` attribute (needs just 1.27+).
- A setup recipe never replaces something that exists: it prints `  - <name> already exists in <namespace>, skipping.`
- Secret values reach `kubectl` through files or stdin, never as arguments.
- The template creates and stores no credential for CI. No `gh secret set`, no `deploy/ci-access.yaml`, no
  kubeconfig recipe, no commented-out provider steps in the workflow.
- Deploy workflow: `workflow_dispatch` only; no `id-token` permission in the template.
- Docs link: `https://metrino.github.io/metrino/deployment.html#let-github-log-in-to-your-cluster`.
- Wording generic (no district, mentor or VT Discovery names); Kubernetes terms explained at first use.
- Actions pinned by SHA as now; `just` pinned to 1.59.0 in both workflows.

## Review Focus

1. **Names changed after the setup recipes ran** (Secrets live in the old namespace, or the certificate names the
   old app). Expected: `just deploy` checks that `trino-password`, `trino-internal-secret` and `trino-tls` exist in
   `namespace` before Helm, and fails naming each missing one and the recipe that makes it. (Task 2)
2. **An invalid name in the justfile** (`My_App`, 41+ characters). Expected: every recipe that uses the names fails
   first, explaining the rule, before any `kubectl` or `helm` call. (Task 2)
3. **A setup recipe run twice** (or all of them re-run after one failed). Expected: existing items are skipped with
   the "already exists" line; nothing is replaced. (Task 1)
4. **Deploy run before the login step is replaced** (including in the template repo itself). Expected: it fails at
   that step with the docs link, before Helm runs. (Task 3)
5. **An empty Google client secret** (Enter pressed by mistake). Expected: `create-web-secret` refuses and creates
   nothing. (Task 1)

---

### Task 1: Setup functions and recipes

**Files:**
- Create: `scripts/setup-lib.sh`, `tests/setup.bats`
- Modify: `justfile` (the setup recipes), `tests/helpers.bash` (add `just` to `use_stubs`'s tool list; add
  `load_setup_lib`, which sources `setup-lib.sh`; `load_lib` stays for the old tests until Task 4)

**Interfaces:**
- Produces, in `scripts/setup-lib.sh` (sourced; moved from `install-lib.sh` where noted):
  - `secret_exists NS NAME`, `trino_host APP`, `valid_app_name NAME` (moved unchanged)
  - `valid_namespace NAME`: `^[a-z0-9]([-a-z0-9]*[a-z0-9])?$`, at most 63 characters
  - `create_namespace NS` → `  ✓ namespace NS` or the skip line
  - `create_login_secrets NS` → `trino-password` (from `create_trino_secrets`' first part)
  - `create_shared_secret NS` → `trino-internal-secret`
  - `create_tls_secret NS APP` → `trino-tls`, ending `  ✓ trino-tls (valid for 825 days)`
  - `create_web_secret NS CLIENT_ID`: client secret on stdin; exits 1 with `The client secret is empty.` if empty
  - Skip line: `  - <name> already exists in <NS>, skipping.`
- Produces, in the justfile: recipes `create-namespace`, `create-login-secrets`, `create-shared-secret`,
  `create-tls-secret`, `create-web-secret client-id`, each commented `# [setup, run once] ...`. `create-web-secret` asks
  `Google client secret (hidden): ` with `read -rs` and pipes it to the function.

- [ ] **Step 1: Write the failing tests** in `tests/setup.bats`, ported from `tests/install-cluster.bats`'s
  `create_trino_secrets`/`create_web_secret` tests and split per function, plus:
  - `create_namespace` skips an existing namespace (stub `get namespace ns` succeeds): skip line, no `create namespace`.
  - Each of the four Secret functions, when its Secret exists: the skip line and no `create secret generic <name>`.
  - `create_web_secret ns id <<< ""`: status 1, `The client secret is empty.`, no `create` call.
  - The recipes: with stubs, `just create-tls-secret` (run in a copy of the repo) calls `openssl req` with
    `DNS:metrino-trino.metrino.svc.cluster.local`; `just --list` shows `[setup, run once]` on each of the five
    setup recipes and on no other.

- [ ] **Step 2: Run them and confirm they fail** (`tests/run.sh tests/setup.bats`): functions not found.

- [ ] **Step 3: Write `scripts/setup-lib.sh` and the setup recipes.** Each recipe: `#!/usr/bin/env bash`,
  `set -euo pipefail`, `source scripts/setup-lib.sh`, call the function with `{{namespace}}`/`{{app}}`.

- [ ] **Step 4: Run all tests and shellcheck; confirm they pass.**

- [ ] **Step 5: Commit:** "Add run-once setup recipes"

### Task 2: Names at the top of the justfile, and `just deploy`

**Files:**
- Modify: `justfile` (variables, prelude, `deploy` replacing `upgrade`, `test`, `template`, `rotate-api-key`,
  `renew-tls`), `values.yaml` (marker comments removed; comments say what to put on each line)
- Create: `tests/justfile.bats`

**Interfaces:**
- Consumes: `valid_app_name`, `valid_namespace`, `secret_exists`, `create_tls_secret` (Task 1).
- Produces: `app`, `namespace`, `metrino_version` justfile variables; private recipe `_check-names` that every
  recipe using the names depends on, failing with
  `app in the justfile must be lowercase letters, digits and hyphens, start with a letter, and be at most 40 characters.`
  (and the namespace equivalent); `deploy` runs, after `_check-names` and the Secrets check,
  `helm upgrade --install {{app}} <chart> --version {{metrino_version}} -n {{namespace}} -f values.yaml --set-file accessPolicy.rules=rules/rules.rego --wait --timeout 10m`
  (no `--version` when `METRINO_CHART` is a local path, as now).

- [ ] **Step 1: Write the failing tests** in `tests/justfile.bats`, running `just` in a repo copy with stubs:
  - `just deploy` with all three Secrets present: the `helm` call matches
    `upgrade --install metrino oci://ghcr.io/metrino/metrino/charts/metrino --version 0.1.0 -n metrino -f values.yaml`.
  - With `app := "data"` and `namespace := "analytics"` written into the copy's justfile: helm gets `data` and
    `-n analytics`.
  - `just deploy` with `trino-tls` missing: status 1, output names `trino-tls` and `just create-tls-secret`, no
    `helm` call.
  - `app := "My_App"`: `just deploy` and `just create-namespace` both fail with the rule, and `calls` is empty.
  - `values.yaml` has no `# install.sh:` comments.

- [ ] **Step 2: Run them and confirm they fail.**

- [ ] **Step 3: Implement.** Replace the prelude's `read_marked` calls with the variables; `test` renders with
  `{{app}}`/`{{namespace}}`; `renew-tls` uses `create_tls_secret`.

- [ ] **Step 4: Run all tests, shellcheck and `just test`; confirm they pass.**

- [ ] **Step 5: Commit:** "Read the names from the top of the justfile"

### Task 3: Deploy workflow with a login step to replace

**Files:**
- Modify: `.github/workflows/deploy.yaml`, `.github/workflows/check.yaml` (nothing reads markers),
  `scripts/require-reachable.sh`, `tests/require-reachable.bats`
- Create: `tests/workflows.bats`

**Interfaces:**
- Consumes: `just deploy` (Task 2), `just test`.
- Produces: the step named `Log in to your cluster`, which runs
  `echo "::error::Set up how this workflow logs in to your cluster: <docs link>"; exit 1`.

- [ ] **Step 1: Write the failing tests.**
  - `tests/workflows.bats` (yq): `deploy.yaml`'s `.on | keys` is `["workflow_dispatch"]`; its permissions have no
    `id-token`; the `Log in to your cluster` step's `run` contains `exit 1` and the docs link; a later step runs
    `scripts/require-reachable.sh`, and the last step runs `just deploy`; no step mentions `secrets.`;
    `env` has no `RELEASE_NAME`/`NAMESPACE`.
  - `tests/require-reachable.bats`: the Unauthorized case says `Check the "Log in to your cluster" step` and
    doesn't mention `AGENTS.md` or `KUBECONFIG`.

- [ ] **Step 2: Run them and confirm they fail.**

- [ ] **Step 3: Rewrite `deploy.yaml`:** keep `concurrency`, `contents: read`, the paid-plan `environment` comment
  and the push-trigger comment. Steps: the install-check step is removed; checkout; setup-helm; setup-just
  (pinned as in `check.yaml`); the login step, whose comment says to replace it with your cloud provider's login
  actions (see the docs link), that it needs `id-token: write` under permissions, and that a self-hosted runner is
  the option for a private API; require-reachable; `just deploy`. Update `require-reachable.sh`'s non-network
  messages to point at the login step.

- [ ] **Step 4: Run tests and actionlint; confirm they pass.**

- [ ] **Step 5: Commit:** "Leave CI's login to the provider's own actions"

### Task 4: Remove the install script and the CI account

**Files:**
- Delete: `install.sh`, `scripts/install-lib.sh`, `deploy/ci-access.yaml`, `scripts/new-ci-kubeconfig.sh`,
  `tests/install.bats`, `tests/install-lib.bats`, `tests/install-cluster.bats`
- Modify: `justfile` (drop the `install` recipe), `.github/workflows/check.yaml` (shellcheck file list),
  `tests/helpers.bash` (drop `load_lib`)

- [ ] **Step 1: Write the failing test** in `tests/workflows.bats`: no tracked file (`git ls-files`), except
  `tests/workflows.bats` itself, mentions `install.sh`, `install-lib`, `ci-access`, `new-ci-kubeconfig`,
  `github-deployer` or `read_marked`.

- [ ] **Step 2: Run it and confirm it fails** (the files still exist).

- [ ] **Step 3: Delete the files and every reference** (README and AGENTS.md references are rewritten in Task 5;
  until then, remove the sentences so the test passes).

- [ ] **Step 4: Run all tests, shellcheck, actionlint and `just test`; confirm they pass.**

- [ ] **Step 5: Commit:** "Remove the install script and the CI account"

### Task 5: AGENTS.md and README for the new flow

**Files:**
- Modify: `AGENTS.md`, `README.md`

**Interfaces:**
- Consumes: recipe names (Tasks 1–2), the docs anchor `#let-github-log-in-to-your-cluster` (Task 7).

- [ ] **Step 1: Rewrite `AGENTS.md`'s file table, setup checklist and "How deploys work"** for the justfile flow
  (the six steps in the spec's "metrino's docs" list).

- [ ] **Step 2: Replace "Moving to passwordless login" with "CI's login to the cluster":**
  - Ask which provider runs the cluster.
  - Recommend that provider's actions, linking the same three links per provider as the docs (Task 7 picks them;
    use the same URLs).
  - Write the login step in the person's repo only when asked, from the action's own docs, and add
    `id-token: write`.
  - Never store the person's own kubeconfig as a secret. The kubeconfig fallback is discouraged and namespace-limited
    only; point at the docs.
- Rules section: replace "ask before `install.sh`" with the setup recipes and `just deploy`; drop the KUBECONFIG
  recovery entry.

- [ ] **Step 3: Rewrite the README's quick start** to the six steps, with a link to the login section.

- [ ] **Step 4: Check:** every recipe and file named exists (`just --summary`, `ls`); every link returns 200; the
  wording grep finds nothing. Commit: "Update the README and agent instructions for the justfile setup"

### Task 6: End-to-end check on kind

- [ ] **Step 1:** Create a kind cluster with the locally built identity image loaded (as in the previous plan's
  Task 10), in a scratch clone of the template.
- [ ] **Step 2:** Run `just create-namespace create-login-secrets create-shared-secret create-tls-secret`. Expected:
  four ✓ lines. Run it again. Expected: four skip lines, and the Secrets' `resourceVersion`s unchanged.
- [ ] **Step 3:** Make a namespace-limited kubeconfig by hand (ServiceAccount, RoleBinding to `edit`, token), as
  the docs' fallback describes, and run `KUBECONFIG=<it> METRINO_CHART=<local> just deploy`. Expected: success and
  every pod `Running`. This checks both the recipe and that the fallback's limited rights suffice.
- [ ] **Step 4:** Delete `trino-tls` and run `just deploy`. Expected: fails naming `trino-tls` before Helm.
- [ ] **Step 5:** Delete the cluster and the scratch files. Fix anything found in the owning task, with a test.

### Task 7: metrino's docs

**Files:**
- Modify: `docs/deployment.md` (on `agents-design-docs`; uncommitted section from the previous plan is rewritten)

**Interfaces:**
- Produces: anchors `#using-the-deploy-template-recommended` and `#let-github-log-in-to-your-cluster`.

- [ ] **Step 1: Pick the link targets** for each provider (action, OIDC trust guide, namespace access) from the
  current docs, and the Kubernetes service account docs for the fallback; `curl` each for 200.

- [ ] **Step 2: Rewrite the template section** as the spec's six-step list, with `### Let GitHub log in to your
  cluster` (three providers, then the two-or-three-sentence fallback). Prerequisites: `just` required for the
  template. Upgrading: `metrino_version` in the justfile.

- [ ] **Step 3: Build:** `npm run docs:build`; grep `dist/deployment.html` for both anchors. Expected: build
  passes, anchors exist. Re-run Task 5's link check against these anchors.

- [ ] **Step 4: Show the user the changed sections; commit only after they approve:**
  "Recommend the deploy template in the deployment docs".

### Task 8: Publish (the user's go-ahead at each step)

Unchanged from the previous plan's Task 12, Steps 1–5, except that Step 3's Deploy check expects the
`Log in to your cluster` error, and Step 4 sets `metrino_version` in the justfile.
