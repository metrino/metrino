# Deployment Restructure and Security Stack Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the Helm chart and the Trino image deployable anywhere (catalogs, plugins and access rules are
deployment configuration, not baked in), then land the identity and access work from
`feat/identity-and-access-2` on top of that structure as small PRs that each deploy safely on merge.

**Architecture:** The Trino image only works around VT Discovery's CPUs (no x86-64-v3); on other hardware the
official `trinodb/trino` image works unchanged. The chart's `helm/values.yaml` holds portable defaults and
`deploy/discovery-values.yaml` holds what is specific to VT Discovery. Catalogs come from the Trino chart's
`catalogs` value, plugins from volumes, and the OPA access rules from a file passed with `--set-file`. The
security work (reverse proxy, group sync, Rego policy) is ported from the finished reference branch, not
replayed commit by commit.

**Tech Stack:** Helm 3 (Trino chart 1.45.0, Bitnami PostgreSQL 18.11.3), Trino 484, OPA 1.21.2, Go 1.25
(built with `golang:1.27.3`), Metabase OSS v0.63, Docker Compose, Postman CLI, GitHub Actions.

**Spec:** the design in `docs/identity-and-access.md` at commit `8376fc1` (the reference), plus this
restructure, agreed in conversation on 2026-10-28/29 and summarised in the Architecture above. Production
keeps the tpch and tpcds catalogs it has today.

## Global Constraints

- Reference code is `feat/identity-and-access-2` at `8376fc1`. Copy finished files from it with
  `git checkout 8376fc1 -- <path>`. Never modify, rebase or delete that branch or any existing commit.
- Never commit `notes.txt`, `pr-description.md` or `implementation-prompt.md`.
- Do not push, open PRs or merge (the user does). Merging to `main` deploys to production.
- No changes to the Kubernetes cluster. Read-only `kubectl` is fine.
- Nothing secret is committed beyond the local-dev test credentials already in the repo (`q1q1q1q1`, `sample`).
- Pin every new container image to an exact version: `alpine:3.24.2`, `golang:1.27.3`,
  `openpolicyagent/opa:1.21.2-static`.
- Comments explain themselves. Never cite "Decision N", a task number or a PR letter in code or comments.
- The Trino Dockerfile changes only to remove things. It must stay a copy of official Trino onto
  `eclipse-temurin:25-jre-noble`.
- One commit per task, with a message ending in `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Every PR leaves production working on its own, and lists its before-merge steps in its PR description.
- Run one compose stack at a time: two stacks on different Docker contexts clash on ports 5432, 8080, 8090.
  If Docker Desktop's socket is down, prefix docker commands with `DOCKER_CONTEXT=default`.

**Full-stack check** (referred to by tasks below), run from the repo root:

```bash
docker compose down -v
docker compose up --build --wait --wait-timeout 300
test "$(timeout 300 docker wait metabase-setup)" -eq 0 && docker compose logs metabase-setup | tail -5
just test
```

Expected: setup exits 0 and Postman reports `0` failed assertions.

**Render helpers** (referred to by tasks below), with `SCRATCH` set to the session scratchpad:

```bash
helm dependency build helm >/dev/null
render() { helm template school-data-aggregator helm --namespace school-data-aggregator "$@"; }
```

## PR Stack

| PR | Branch | Base | Tasks |
|---|---|---|---|
| S1 | `fix/close-trino-ingress` | `main` | 1, 2 |
| A1 | `refactor/trino-image-cpu-only` | `main` | 3 |
| A2 | `refactor/portable-helm-chart` | S1 | 4 |
| A3 | `docs/trino-plugins-in-helm` | A2 | 5 |
| B1 | `feat/queries-run-as-metabase-user` | A2 | 6 |
| B2 | `feat/trino-group-sync` | B1 | 7 |
| B3 | `feat/opa-access-rules` | B2 | 8, 9 |
| B4 | `feat/metabase-per-role-checks` | B3 | 10 |

Merge order: S1, A1, A2, then A3 and B1 to B4 in order. A1 is independent of all others. After a base PR
merges, the next PR is retargeted to `main`; if the base was squash-merged, rebase the next branch onto
`main` (these are new branches, so this rewrites nothing that existed before).

## Review Focus

1. **A merged PR breaks production before its manual steps are done.** B1 adds a container whose
   `secretKeyRef` names `metabase-api-key`; without that Secret the Metabase pod never starts. Each PR
   description lists its before-merge steps, and Task 6 adds a render check that the Secret name is the one
   the README tells people to create.
2. **The chart rendered without the Discovery values file.** Someone on other hardware runs `helm install`
   with only their own values and must get the official Trino image and no catalogs. Task 4 checks a render
   with no `-f`.
3. **The rules ConfigMap in its three states:** no rules file (Administrators only), a rules file passed with
   `--set-file`, and `accessPolicy.create=false` (bring your own policy). Task 8 renders all three.
4. **The plugin download fails or the zip changes upstream.** Trino must not start with a missing or altered
   plugin. Task 3 checks a wrong hash makes the download service fail and Trino not start.
5. **Two rules files loaded together.** The sample rules (`opa/`) and the production rules (`deploy/opa/`)
   both define `data.trino.rules`; loading both is a compile error. Task 8 runs them as separate test runs
   and Task 9 wires compose and CI so they are never loaded together.

---

## PR S1: close Trino's public ingress

### Task 1: Commit this plan

**Files:**
- Create: `docs/superpowers/plans/2026-10-29-deployment-restructure-and-security-stack.md` (this file)

- [ ] **Step 1:** `git switch -c fix/close-trino-ingress main`. The plan file is untracked in the working tree
  and carries over.
- [ ] **Step 2:** Commit it alone: `git add docs/superpowers/plans/2026-10-29-deployment-restructure-and-security-stack.md`,
  message `Plan the deployment restructure and the security PR stack`.

### Task 2: Remove the Trino ingress rule and add the NetworkPolicy

**Files:**
- Modify: `helm/templates/ingress.yaml` (delete the `trino-capstone-data-agg.discovery.cs.vt.edu` rule)
- Modify: `helm/values.yaml` (add `trino.networkPolicy`)
- Modify: `README.md` (one sentence under Deployment)

**Interfaces:**
- Produces: `trino.networkPolicy` in `helm/values.yaml`, allowing TCP 8080 only from pods labelled
  `app.kubernetes.io/name: school-data-aggregator` and `app.kubernetes.io/component: metabase`. B1's Metabase
  pod keeps these labels.

- [ ] **Step 1: Record the current render.** On `main`:
  `render --set trino.image.tag=test > "$SCRATCH/s1-before.yaml"`; confirm
  `grep -c 'kind: NetworkPolicy' "$SCRATCH/s1-before.yaml"` prints `0` and
  `grep -c trino-capstone-data-agg "$SCRATCH/s1-before.yaml"` prints `1`.
- [ ] **Step 2: Change the chart.** Delete the second rule from `ingress.yaml`. Copy the `networkPolicy`
  block, with its comment, from `git show 8376fc1:helm/values.yaml` into `trino:` in `helm/values.yaml`.
- [ ] **Step 3: Check the render.** `render --set trino.image.tag=test > "$SCRATCH/s1-after.yaml"`.
  Expected: `grep -c 'kind: NetworkPolicy'` prints `2` (ours plus the chart's pod-to-pod policy),
  `grep -c trino-capstone-data-agg` prints `0`, and `diff` against `s1-before.yaml` shows only those two
  changes. `helm lint helm` reports `0 chart(s) failed`.
- [ ] **Step 4: README.** Under "## Deployment", add: Trino has no ingress; only the Metabase pod can reach it
  inside the cluster, because Trino trusts the user name any client sends.
- [ ] **Step 5: Commit** `helm/templates/ingress.yaml helm/values.yaml README.md`, message
  `Let only Metabase reach Trino: remove the public ingress rule, add a NetworkPolicy`.

**Before merging (PR description):** in Metabase, Admin > Databases > trino must use host
`school-data-aggregator-trino`, port `8080`, not `trino-capstone-data-agg.discovery.cs.vt.edu`. Anyone using
the public Trino URL directly loses access. Whether the cluster's CNI enforces NetworkPolicy is unconfirmed;
if it doesn't, the policy has no effect but does no harm.

---

## PR A1: the Trino image only works around the CPU limit

### Task 3: Move catalogs and the openapi plugin out of the image

**Files:**
- Modify: `trino/Dockerfile`
- Delete: `trino/config.properties` (nothing copies or mounts it; only a commented-out line names it)
- Modify: `compose.yaml` (`trino` service, new `trino-plugins` service, new volume `trino-openapi-plugin`)

**Interfaces:**
- Produces: compose service `trino-plugins` that leaves the openapi plugin's jars in volume
  `trino-openapi-plugin`, mounted read-only into `trino` at `/usr/lib/trino/plugin/openapi`. Plugin source:
  `https://github.com/nineinchnick/trino-openapi/releases/download/v2.1/trino-openapi-2.1.zip`, sha256
  `a2b27bffde6f9f1416d30daa0ae8d5baecb2490bf08f86711dcc99af35936b85` (all 81 jars are under
  `trino-openapi-2.1/`, no subdirectories). Task 5 reuses the same URL, hash and command.

- [ ] **Step 1: Write the failing check.** `git switch -c refactor/trino-image-cpu-only main`. Build the image
  and list what it bakes in:
  `docker build -q -t trino-cpu-check trino && docker run --rm --entrypoint ls trino-cpu-check /etc/trino/catalog /usr/lib/trino/plugin/openapi`.
  Today it lists `example_jdbc.properties openapi.properties` and the jars. The target is that both
  paths are missing.
- [ ] **Step 2: Strip the Dockerfile.** Delete the openapi `RUN curl ... unzip` block, both
  `COPY catalog/...` lines, and the `# COPY config.properties` / `# Configure trino here :)` comments. Drop
  `unzip` and `curl` from `apt-get install` (keep `less`; Trino's `health-check` uses only bash builtins).
  Extend the top comment: this image exists only for the CPU difference; configure Trino through the Helm
  chart's values or compose mounts, not here. `git rm trino/config.properties`.
- [ ] **Step 3: Run the check.** Rebuild as in Step 1. Expected: `ls` fails with
  `No such file or directory` for both paths.
- [ ] **Step 4: Compose.** In the `trino` service, mount `./trino/catalog:/etc/trino/catalog:ro` and
  `trino-openapi-plugin:/usr/lib/trino/plugin/openapi:ro`, and add `depends_on: trino-plugins:
  condition: service_completed_successfully`. Add the `trino-plugins` service: image `alpine:3.24.2`,
  volume `trino-openapi-plugin:/plugin`, environment `PLUGIN_URL` and `PLUGIN_SHA256` (values above), and a
  `sh -euc` command that exits 0 if `/plugin/.sha256` already holds `$PLUGIN_SHA256`; otherwise downloads
  with `wget -qO /tmp/plugin.zip`, checks it with `sha256sum -c`, empties `/plugin`, runs
  `unzip -jq /tmp/plugin.zip -d /plugin`, then writes `$PLUGIN_SHA256` to `/plugin/.sha256`. Comment that
  Trino plugins live outside the image so the image stays a plain copy of official Trino.
- [ ] **Step 5: Check a bad hash fails closed.**
  `docker compose run --rm -e PLUGIN_SHA256=0000 trino-plugins; echo "exit $?"`. Expected: a checksum
  mismatch from `sha256sum` and a non-zero exit. Because `trino` waits for `service_completed_successfully`,
  compose won't start Trino after such a failure.
- [ ] **Step 6: Full-stack check.** Expected: setup exits 0, Postman `0` failed, and
  `docker compose exec trino trino --execute "SHOW CATALOGS"` lists `example_jdbc` and `openapi`.
- [ ] **Step 7: Commit** `trino/Dockerfile trino/config.properties compose.yaml`, message
  `Keep catalogs and plugins out of the Trino image; compose mounts them`.

**Production:** no change. The Trino chart's catalog ConfigMap already hides the image's catalogs, and
production has no openapi catalog.

---

## PR A2: a portable chart with Discovery's settings in their own file

### Task 4: Split the values, template the ingress, deploy with `-f`

**Files:**
- Modify: `helm/values.yaml` (portable defaults only)
- Create: `deploy/discovery-values.yaml`
- Modify: `helm/templates/ingress.yaml` (render from `ingress.*` values)
- Modify: `.github/workflows/deploy-prod.yaml` (`-f deploy/discovery-values.yaml`)
- Create: `docs/deployment.md`
- Modify: `README.md` (command-line deploy, link to `docs/deployment.md`)

**Interfaces:**
- Produces, in `helm/values.yaml`:
  - `ingress.enabled: false`, `ingress.host: ""`, `ingress.annotations: {}`. The template renders one rule,
    host `ingress.host`, to `metabase-service` port 80, only when `ingress.enabled`.
  - `trino.catalogs: {}`, with a comment that the Trino chart otherwise adds tpch and tpcds.
  - No `trino.image` and no `trino.imagePullSecrets`: the Trino chart's default (official `trinodb/trino`,
    tag = its appVersion, 484) applies.
- Produces, in `deploy/discovery-values.yaml`: `trino.image` (registry `ghcr.io`, repository
  `kemley76/school-data-agg-trino`, tag set by CI), `trino.imagePullSecrets: [{name: ghcr-pull}]`,
  `trino.catalogs` with `tpch` and `tpcds` exactly as the Trino chart's defaults, and `ingress` (enabled,
  host `capstone-data-agg.discovery.cs.vt.edu`, annotation
  `nginx.ingress.kubernetes.io/whitelist-source-range: 0.0.0.0/0,::/0`). Later PRs add Discovery-only
  values here.

- [ ] **Step 1: Record the current render.** `git switch -c refactor/portable-helm-chart fix/close-trino-ingress`;
  `render --set trino.image.tag=test > "$SCRATCH/a2-before.yaml"`.
- [ ] **Step 2: Move the values and template the ingress** as listed under Interfaces. Header comment in
  `helm/values.yaml`: defaults that work on any cluster; VT Discovery's settings are in
  `deploy/discovery-values.yaml`. Header comment in `deploy/discovery-values.yaml`: why the custom Trino
  image exists (CPU) and that CI passes this file.
- [ ] **Step 3: Check Discovery's render is unchanged.**
  `render -f deploy/discovery-values.yaml --set trino.image.tag=test > "$SCRATCH/a2-after.yaml"`, then
  `diff "$SCRATCH/a2-before.yaml" "$SCRATCH/a2-after.yaml"`. Expected: no output. Fix the template or values
  until it is empty.
- [ ] **Step 4: Check the portable render.** `render > "$SCRATCH/a2-portable.yaml"`. Expected:
  `grep -cE 'image: "?trinodb/trino:484' "$SCRATCH/a2-portable.yaml"` prints `2` (coordinator and worker),
  `grep -c 'kind: Ingress'` prints `0`, and the catalog ConfigMap has no `tpch.properties`.
  `helm lint helm` and `helm lint helm -f deploy/discovery-values.yaml` both report `0 chart(s) failed`.
- [ ] **Step 5: CI.** In `deploy-prod.yaml`, add `-f deploy/discovery-values.yaml` to `helm upgrade` and
  `helm lint`.
- [ ] **Step 6: Docs.** `docs/deployment.md`, short sections:
  - **Values files:** what is in each.
  - **Adding a catalog:** a `trino.catalogs` example for PostgreSQL with
    `connection-password=${ENV:PG_PASSWORD}`, and `trino.envFrom` with a `secretRef`.
  - **Plugins:** connector plugins are not in the image. They go on a volume at
    `/usr/lib/trino/plugin/<name>` on the coordinator and every worker (Task 5 fills in how).
  - **Another cluster:** to deploy elsewhere, drop the Discovery file and the official image is used.

  README: the command-line deploy gains `-f deploy/discovery-values.yaml`, plus a link to
  `docs/deployment.md`.
- [ ] **Step 7: Commit** all files above, message
  `Keep VT Discovery's settings in their own values file so the chart deploys anywhere`.

**Production:** none. The render diff is empty.

---

## PR A3: connector plugins in Helm

### Task 5: Document and example the plugin volume

**Files:**
- Create: `deploy/examples/openapi-plugin-values.yaml`
- Modify: `docs/deployment.md` (Plugins section)

**Interfaces:**
- Consumes: the plugin URL, hash and download command from Task 3.
- Produces: an example values file setting, for both `coordinator` and `worker`, an `emptyDir` volume named
  `openapi-plugin` mounted at `/usr/lib/trino/plugin/openapi` (`additionalVolumes`, `additionalVolumeMounts`),
  and `initContainers.coordinator` and `initContainers.worker` each running the Task 3 command in
  `alpine:3.24.2` with the volume at `/plugin`, as user 65534 with `allowPrivilegeEscalation: false`.

- [ ] **Step 1:** `git switch -c docs/trino-plugins-in-helm refactor/portable-helm-chart`. Write the example
  file.
- [ ] **Step 2: Check the render.**
  `render -f deploy/discovery-values.yaml -f deploy/examples/openapi-plugin-values.yaml --set trino.image.tag=test`.
  Expected: the coordinator and the worker Deployment each have one init container and one mount at
  `/usr/lib/trino/plugin/openapi`; `helm lint` passes with both files.
- [ ] **Step 3: Check the init command.** Run the rendered command with
  `docker run --rm --user 65534 -v "$SCRATCH/plugin:/plugin" alpine:3.24.2 sh -euc '<command>'`
  (with `$SCRATCH/plugin` created and `chmod 777`). Expected: exit 0 and 81 `.jar` files in
  `$SCRATCH/plugin`.
- [ ] **Step 4: Docs.** In the Plugins section, describe both ways to fill the volume:
  - **Download at startup:** this example, which needs egress to the download host.
  - **A PVC the deployer fills:** for private JARs. If workers run on several nodes, it needs ReadOnlyMany
    or ReadWriteMany storage.
- [ ] **Step 5: Commit** both files, message `Show how to add a connector plugin through Helm values`.

**Production:** none. CI does not pass the example file.

---

## PR B1: queries run in Trino as the Metabase user

### Task 6: Port the reverse proxy and the shared identity module

**Files:**
- Create from reference: `trino/identity/go.mod`, `trino/identity/Dockerfile`,
  `trino/identity/metabase/metabase.go`, `trino/identity/metabase/metabase_test.go`,
  `trino/identity/cmd/reverse-proxy/main.go`, `trino/identity/cmd/reverse-proxy/main_test.go`
- Delete: `trino/reverse-proxy/` (main's older proxy)
- Modify: `compose.yaml`, `helm/values.yaml`,
  `deploy/discovery-values.yaml`, `helm/templates/metabase-deployment.yaml`, `helm/templates/_helpers.tpl`
- Modify: `.github/workflows/build-and-test.yaml`, `.github/workflows/deploy-prod.yaml`, `justfile`, `README.md`
- Create: `docs/identity-and-access.md`

**Interfaces:**
- Produces: the Go module `github.com/kemley76/vt-cs-capstone/trino/identity`. Its `metabase` package is
  `NewClient(url, apiKey, apiKeyFile string) *Client`, `NewClientFromEnv() (*Client, error)`,
  `(*Client).User(id int) (User, error)`, `Users() ([]User, error)`, `Groups() ([]Group, error)`,
  `ErrNotFound`, `AllUsers`. Task 7 adds `cmd/group-sync` to the same module and image.
- Produces: image `school-data-agg-identity`, whose command is `reverse-proxy` or `group-sync`, and the
  values `trino.identityImage.{registry,repository,tag}` (`ghcr.io`, `kemley76/school-data-agg-identity`,
  tag required) and `metabase.apiKeySecret.{name,key}` (`metabase-api-key`, `api-key`), both in
  `helm/values.yaml`. `metabase.imagePullSecrets: [{name: ghcr-pull}]` goes in `deploy/discovery-values.yaml`.
- Produces: helper `school-data-aggregator.trino.url` in `_helpers.tpl`.

- [ ] **Step 1: Port the code.** `git switch -c feat/queries-run-as-metabase-user refactor/portable-helm-chart`.
  `git checkout 8376fc1 -- trino/identity/go.mod trino/identity/Dockerfile trino/identity/metabase trino/identity/cmd/reverse-proxy`;
  `git rm -r trino/reverse-proxy`.
- [ ] **Step 2: Run the tests.** `just test-go` after adding the recipe from the reference `justfile`.
  Expected: `ok` for `.../metabase` and `.../cmd/reverse-proxy`.
- [ ] **Step 3: Compose.** Take the reference `trino-reverse-proxy` service, minus any group-sync dependency.
  Remove `profiles: [rls]` from it. In `metabase-setup`, add `depends_on: trino-reverse-proxy` and change
  `TRINO_HOST`/`TRINO_PORT` defaults to `trino-reverse-proxy`/`9090`, as in the reference. Leave OPA in its
  `rls` profile.
- [ ] **Step 4: Helm.** Copy into `metabase-deployment.yaml` the reference `trino-reverse-proxy` container and
  the `imagePullSecrets` block. Copy the `trino.url` helper into `_helpers.tpl`. Add the values listed under
  Interfaces, with the reference comments.
- [ ] **Step 5: Check the render.** `render -f deploy/discovery-values.yaml --set trino.image.tag=t --set trino.identityImage.tag=t`.
  Expected: the Metabase Deployment has containers `metabase` and `trino-reverse-proxy`; the proxy's
  `TRINO_URL` is `http://school-data-aggregator-trino:8080`; its `secretKeyRef` is
  `name: metabase-api-key, key: api-key`, the same name as the README's `kubectl create secret` command.
  Rendering without `trino.identityImage.tag` fails with `trino.identityImage.tag is required`.
- [ ] **Step 6: CI.**
  - **build-and-test:** add the `unit-tests` job with only the Go step from the reference (no OPA step yet).
  - **deploy-prod:** build and push both images with one tag, as in the reference, and add
    `--set trino.identityImage.tag="$IMAGE_TAG"`.
- [ ] **Step 7: Docs.**
  - **`docs/identity-and-access.md`:** take the reference file. Replace its "Implementation" section with a
    link to this plan, and change `helm/opa/rules.rego` to `opa/rules.rego` (sample) and
    `deploy/opa/rules.rego` (production) wherever it names the rules file.
  - **README:** add the reference "Metabase API key" and "Metabase's Trino connection" sections, and update
    the deploy command. Of the "Metabase's Trino connection" section, omit the sentence about the policy
    denying `trino` (that arrives in B3).
- [ ] **Step 8: Full-stack check.** Expected: Postman `0` failed;
  `docker compose logs trino-reverse-proxy` shows `Metabase user 1 is admin@example.com` for dashboard
  queries.
- [ ] **Step 9: Commit**, message `Run each Metabase query in Trino as the Metabase user who ran it`.

**Production:** Trino now sees each person's email instead of `trino`. The policy still allows everything.
**Before merging:**
- create the `metabase-api-key` Secret (README); the Metabase pod won't start without it;
- point Metabase's Trino connection at `127.0.0.1:9090`;
- confirm `ghcr-pull` can pull `school-data-agg-identity`.

---

## PR B2: the group sync gives Trino Metabase's groups

### Task 7: Port the group sync, the test users and the group provider

**Files:**
- Create from reference: `trino/identity/cmd/group-sync/main.go`, `trino/identity/cmd/group-sync/main_test.go`,
  `trino/group-provider.properties`, `metabase/test-users.json`, Postman `Auth/Login as Analyst.request.yaml`,
  `Auth/Login as Teacher.request.yaml`, `postman/environments/Testing Environment.environment.yaml`
- Modify from reference: `metabase/setup.sh`, `metabase/dashboards/dashboards.sh`, `metabase/Dockerfile`,
  `metabase/dashboards/manifest.json`, `metabase/dashboards/README.md`
- Modify: `metabase/dashboards/access.sh` (reference minus the result-caching block)
- Modify: `compose.yaml`, `helm/values.yaml`, `README.md`

**Interfaces:**
- Consumes: the `metabase` package from Task 6.
- Produces: `/etc/trino-groups/group.txt` in Trino, lines `Group:email,email`, using Metabase's group names
  except All Users. The manifest's SQL group is renamed from "Analysts (SQL)" to `Analysts`.

- [ ] **Step 1: Port the code and run its tests.** `git switch -c feat/trino-group-sync feat/queries-run-as-metabase-user`;
  `git checkout 8376fc1 -- trino/identity/cmd/group-sync`; `just test-go`. Expected: `ok` for all three
  packages.
- [ ] **Step 2: Port the Metabase setup.** `git checkout 8376fc1 --` the files listed as "from reference"
  above. In `access.sh`, take the reference file, then delete from `# No result caching:` through
  `echo "access: result caching off"` (B4 adds it), and the header's "and turns off Metabase's result
  cache". In `metabase/dashboards/README.md`, leave out the result-caching bullet, the `5. turns off result
  caching` line, and the "and result caching" wording in the file tree.
- [ ] **Step 3: Compose.** From the reference, take:
  - the `trino-group-sync` service and the `trino-groups` volume;
  - in `trino`: the mounts of `group-provider.properties` and `trino-groups`, and `depends_on`
    `trino-group-sync: service_healthy`;
  - in `metabase-setup`: the mounts of `test-users.json` and `trino-groups:/groups:ro`, and the
    `TEST_USERS`/`TEST_USER_PASS` environment replacing `USER_*` and `ANALYST_*`.

  Do not mount `access-control.properties` yet.
- [ ] **Step 4: Helm.** From the reference `helm/values.yaml`, copy `trino.initContainers.coordinator`
  (group-sync), `trino.coordinator.additionalVolumes`, `additionalVolumeMounts` and `additionalConfigFiles`.
- [ ] **Step 5: Check the render.** Expected: the coordinator has a `group-sync` init container with
  `restartPolicy: Always` and the identity image, and `group-provider.properties` appears in the coordinator
  config. `helm lint` passes with the Discovery file.
- [ ] **Step 6: Full-stack check.** Expected:
  - Postman `0` failed, including the two new logins;
  - `docker compose exec trino cat /etc/trino-groups/group.txt` prints exactly three lines:
    `Administrators:admin@example.com`, `Analysts:analyst@example.com` and `Teachers:teacher@example.com`;
  - `docker compose exec trino trino --user analyst@example.com --execute "SELECT current_groups()"`
    prints `[Analysts]`.
- [ ] **Step 7: README.** Add the reference "Users and roles" section up to and including the sync log check,
  and the table without its "Data" column; B3 adds the rules.
- [ ] **Step 8: Commit**, message `Give Trino each user's Metabase groups through the group sync`.

**Production:** groups reach OPA, and nothing enforces them yet. The current `filters.rego` checks a group
named `admin`, which nobody has, and its row filter names a table that doesn't exist.

---

## PR B3: access rules enforced in OPA, supplied by the deployer

### Task 8: The policy in the chart, the rules from values

**Files:**
- Create from reference: `helm/opa/policy.rego`, `helm/opa/tests/helpers.rego`, `helm/opa/tests/policy_test.rego`
- Modify: `helm/opa/policy.rego` (add the default rules)
- Delete: `helm/opa/filters.rego`
- Modify: `helm/templates/opa-configmap.tpl`, `helm/values.yaml`, `helm/.helmignore`, `justfile`

**Interfaces:**
- Produces: `default rules := {}` in `helm/opa/policy.rego`, with a comment that without a rules file only
  Administrators read data. A rules file defines `rules := {...}` in `package trino`.
- Produces: values `accessPolicy.create` (default `true`) and `accessPolicy.rules` (default `""`).
- Produces: ConfigMap `trino-opa-policies`, rendered only when `accessPolicy.create`. It holds every
  `helm/opa/*.rego`, plus `rules.rego` with the contents of `accessPolicy.rules` when that is non-empty.
- Produces: `trino.accessControl` with the two OPA URIs from the reference.
- Removes: `trino.opa.rowFiltersPath`.

- [ ] **Step 1: Port the policy and run its tests.** `git switch -c feat/opa-access-rules feat/trino-group-sync`;
  `git checkout 8376fc1 -- helm/opa/policy.rego helm/opa/tests/helpers.rego helm/opa/tests/policy_test.rego`;
  `git rm helm/opa/filters.rego`.
  `docker run --rm -v "$PWD/helm/opa:/policy:ro" openpolicyagent/opa:1.21.2-static test /policy -v`.
  Expected: a compile error naming `rules` (unsafe or undefined), because no rules file is loaded.
- [ ] **Step 2: Add the default.** Add `default rules := {}` to `policy.rego` with its comment. Re-run Step 1.
  Expected: every test passes.
- [ ] **Step 3: Check the default value.**
  `docker run --rm -v "$PWD/helm/opa:/policy:ro" openpolicyagent/opa:1.21.2-static eval -f raw -d /policy/policy.rego 'data.trino.rules'`.
  Expected: `{}`.
- [ ] **Step 4: Template and values.** Update `opa-configmap.tpl` and add `accessPolicy`, with comments:
  - pass rules with `--set-file accessPolicy.rules=<file>`;
  - to bring your own policy, set `accessPolicy.create=false` and `trino.opa.policyConfigMap`.

  Copy `trino.accessControl` and its comment from the reference, and remove `rowFiltersPath`. Add
  `opa/tests/` to `.helmignore`, from the reference.
- [ ] **Step 5: Render the three states.** Put a one-line file `package trino\nrules := {"x": ["A"]}` in
  `$SCRATCH/r.rego`. Expected:
  - with no `accessPolicy` flags: the ConfigMap has `policy.rego` only;
  - with `--set-file accessPolicy.rules=$SCRATCH/r.rego`: it also has `rules.rego` with that text;
  - with `--set accessPolicy.create=false --set trino.opa.policyConfigMap=mine`: no `trino-opa-policies`
    ConfigMap, and the coordinator's OPA volume names `mine`.

  None contains `tests`.
- [ ] **Step 6: Commit**, message `Enforce read-only access in OPA, with the rules supplied per deployment`.

### Task 9: The sample rules for compose, the production rules for Discovery

**Files:**
- Create: `opa/rules.rego`, `opa/rules_test.rego`: the reference `helm/opa/rules.rego` and
  `helm/opa/tests/rules_test.rego` (`git show 8376fc1:<path> > <new path>`), with the header comment naming
  `opa/rules_test.rego`
- Delete: `opa/filters.rego`
- Create: `deploy/opa/rules.rego`, `deploy/opa/rules_test.rego`
- Create from reference: `trino/access-control.properties`; Postman `Masked Columns/` (its
  `.resources/definition.yaml` and three requests)
- Modify: `compose.yaml`, `justfile`, `.github/workflows/build-and-test.yaml`, `.github/workflows/deploy-prod.yaml`,
  `README.md`, `docs/identity-and-access.md`, `docs/deployment.md`

**Interfaces:**
- Consumes: `default rules := {}` and the test helpers `admin`, `analyst`, `teacher`, `table`, `can_select`
  from Task 8.
- Produces: `deploy/opa/rules.rego`, with `rules := {"tpch": ["Analysts"], "tpcds": ["Analysts"]}` and the
  same header comment as the sample. This is a placeholder until production has real catalogs; review it in
  the PR.

- [ ] **Step 1: Write the production rules test.** `deploy/opa/rules_test.rego`, `package trino_test`:
  - `test_analysts_read_the_test_catalogs`: `can_select(analyst, table("tpch", "tiny", "nation"))` and
    `can_select(analyst, table("tpcds", "tiny", "store"))`;
  - `test_teachers_read_nothing`: `not can_select(teacher, table("tpch", "tiny", "nation"))`;
  - `test_admins_read_everything`: `can_select(admin, table("tpch", "tiny", "nation"))`.
- [ ] **Step 2: Run it before the rules exist.** Run
  `docker run --rm -v "$PWD/helm/opa:/policy:ro" -v "$PWD/deploy/opa:/rules:ro" openpolicyagent/opa:1.21.2-static test /policy /rules -v`.
  Expected: `test_analysts_read_the_test_catalogs` fails.
- [ ] **Step 3: Write `deploy/opa/rules.rego`** as under Interfaces. Re-run. Expected: pass.
- [ ] **Step 4: Sample rules.** Create `opa/rules.rego` and `opa/rules_test.rego` and `git rm opa/filters.rego`.
  Run the same command with `-v "$PWD/opa:/rules:ro"`. Expected: every test passes.
- [ ] **Step 5: `just test-opa`.** Run both commands, sample then Discovery. Never load `opa/` and
  `deploy/opa/` in one run: both define `rules`.
- [ ] **Step 6: Compose.**
  - **`opa` service:** remove `profiles`, use image `openpolicyagent/opa:1.21.2-static`, and mount
    `./helm/opa:/policy:ro` and `./opa:/rules:ro`. Command:
    `run --server --addr=0.0.0.0:8181 --set=decision_logs.console=true /policy /rules`.
  - **`trino` service:** mount `./trino/access-control.properties`, and add `depends_on: opa`.
- [ ] **Step 7: CI.**
  - **`unit-tests`:** run `just test-opa`'s two commands.
  - **`deploy-prod.yaml`:** add `--set-file accessPolicy.rules=deploy/opa/rules.rego` to `helm upgrade` and
    `helm lint`.
- [ ] **Step 8: Full-stack check.** Expected:
  - Postman `0` failed, including Masked Columns, where the teacher's `grade` is `[null]`;
  - the analyst is denied `select * from tpch.tiny.nation` through Metabase native SQL;
  - `docker compose logs opa` shows decisions with `"groups":["Teachers"]`.
- [ ] **Step 9: Docs.**
  - **README "Users and roles":** add the table's Data column and the rules paragraph from the reference,
    naming `deploy/opa/rules.rego` for production and `opa/rules.rego` for compose; restore the
    "Metabase's Trino connection" sentence about `trino`.
  - **`docs/deployment.md`:** add an "Access rules" section with the `--set-file` and
    bring-your-own-policy options.
- [ ] **Step 10: Commit**, message `Add the sample access rules for compose and Discovery's own rules`.

**Production:** the first PR that denies anything. Analysts read tpch and tpcds, admins read everything,
everyone else reads nothing, and nobody writes.
**Before merging:**
- create the Analysts and Teachers groups in the live Metabase, or rename "Analysts (SQL)" to `Analysts`;
- review `deploy/opa/rules.rego`.

---

## PR B4: Metabase-side safeguards

### Task 10: Result caching off, and every card run as each role

**Files:**
- Modify: `metabase/dashboards/access.sh` (restore the reference result-caching block),
  `metabase/dashboards/README.md` (restore the caching bullet and lines removed in Task 7)
- Create from reference: Postman `Databases/Fetch Cache Policy.request.yaml`
- Modify from reference: Postman `Dashboards/Fetch Dashboards.request.yaml`, `Dashboards/Query Dashboard Card.request.yaml`
- Delete: Postman `Dashboards/Validate Dashboard.request.yaml`

- [ ] **Step 1: Write the failing test.** `git switch -c feat/metabase-per-role-checks feat/opa-access-rules`;
  `git checkout 8376fc1 -- "postman/collections/Integration Tests/Databases/Fetch Cache Policy.request.yaml"`;
  then the full-stack check. Expected: Fetch Cache Policy fails, because no root `nocache` policy is set.
- [ ] **Step 2: Restore the caching block** in `access.sh` and the README lines: `git checkout 8376fc1 --
  metabase/dashboards/access.sh metabase/dashboards/README.md`, then confirm that
  `git diff 8376fc1 -- metabase/dashboards` is empty. Then fix one stale line the reference has: the file
  tree in `metabase/dashboards/README.md` says `access.sh` "turns off field values for masked columns",
  which it no longer does. Make it "turns off result caching".
- [ ] **Step 3: Port the per-role dashboard requests** listed above, with `git checkout 8376fc1 --` and
  `git rm` for Validate Dashboard.
- [ ] **Step 4: Full-stack check.** Expected: Postman `0` failed, with the same request and assertion counts
  as the reference (31 requests, 91 assertions).
- [ ] **Step 5: Final comparison.** `git diff 8376fc1 --stat`. Expected: only the intended differences:
  - the plan files;
  - `deploy/`;
  - `opa/` versus `helm/opa/rules.rego` and `helm/opa/tests/rules_test.rego`;
  - `docs/deployment.md` and the docs edits;
  - the Trino Dockerfile, `trino/config.properties`, compose's plugin service and catalog mount;
  - the portable values and the ingress template;
  - the ConfigMap template and the default rules.
- [ ] **Step 6: Commit**, message `Turn off Metabase's result cache and run every dashboard card as each role`.

**Production:** Metabase's root cache policy is set to "No caching". There is no other change.

---

## After this stack

Google sign-in (with Metabase's automatic account creation off) is a separate PR on top of B4, once
the user's Google OAuth client exists. It is not part of this plan.
