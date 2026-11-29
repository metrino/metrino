# Web Frontend Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A website with docs for everyone who has a Metabase group and an admin section for Administrators.
Sign-in is Google through oauth2-proxy. The site has no access to Trino.

**Architecture:** A small Go server (`web/`) trusts `X-Forwarded-Email` because it listens only on loopback
behind oauth2-proxy. On every request it reads the group file its own group-sync sidecar writes, and serves
static files. Its admin API reads the access rules from its own read-only OPA sidecar, which loads the same
policy ConfigMap as Trino's. Compose runs the server without oauth2-proxy, and the tests send the header
themselves.

**Tech Stack:** Go 1.25 (built with `golang:1.27.3`, standard library only), OPA 1.21.2,
oauth2-proxy v7.15.5, Helm 3 (Trino chart 1.45.0), Docker Compose, Postman CLI, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-10-31-web-frontend-design.md`

## Global Constraints

- Never commit `notes.txt`, `pr-description.md` or `implementation-prompt.md`. Stage files by name, never
  `git add -A` or `git add .`.
- Do not push, open PRs or merge unless the user asks. Merging to `main` deploys to production.
- No changes to the Kubernetes cluster. Read-only `kubectl` is fine.
- Nothing secret is committed beyond the local-dev test credentials already in the repo.
- Pin images exactly:
  - `golang:1.27.3`, `alpine:3.24.2`;
  - `openpolicyagent/opa:1.21.2-static`;
  - `quay.io/oauth2-proxy/oauth2-proxy:v7.15.5`;
  - `alpine/k8s:1.33.5` (helm and yq, for render checks).
- Comments explain themselves. Never cite a task number, a PR letter or "Decision N" in code or comments.
- One commit per task, with a message ending in `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Prefix docker commands with `DOCKER_CONTEXT=default`. Run `docker compose down -v` after compose tests.
- The admin group's name is exactly `Administrators` (case-sensitive, as in `helm/opa/policy.rego`). Emails
  compare case-insensitively.
- The web server listens on `127.0.0.1` unless `WEB_HOST` says otherwise. Only compose sets it.

**Full-stack check** (referred to by tasks below), from the repo root:

```bash
docker compose down -v
docker compose up --build --wait --wait-timeout 300
test "$(timeout 300 docker wait metabase-setup)" -eq 0 && docker compose logs metabase-setup | tail -5
just test
docker compose down -v
```

Expected: setup exits 0, and Postman reports `0` failed assertions.

## Before you start

The working tree holds the user's drafts: an uncommitted `web` service in `compose.yaml` (`command:
["web-server"]`) and the untracked `trino/identity/cmd/web-server/`. Both are superseded by `web/`, and the
user has agreed to replace them. Task 1 deletes the untracked directory, which is never staged; its API key
is a local compose key. Task 4 replaces the compose draft.

## PR Stack

| PR | Branch | Base | Tasks |
|---|---|---|---|
| W1 | `feat/web-server` | `feat/sample-connectors-on-discovery` (#81) | 1, 2, 3, 4 |
| W2 | `feat/web-on-discovery` | `feat/web-server` | 5, 6 |

- W1 changes compose, the tests and CI only, so merging it changes nothing on the cluster.
- W2 deploys the pod. Its before-merge steps are the OAuth client and the `web-oauth2-proxy` Secret (Task 6).
  Without the Secret the web pod can't start, but nothing else is affected.

## Review Focus

1. **Kubelet probes can't reach loopback.** A probe on the web server's port 8000 from outside the pod fails,
   and the container is restarted forever. The web container's liveness probe must be an `exec` (`wget` to
   `127.0.0.1`), and OPA's probes must use its diagnostic port 8282. Task 5's render check asserts both.
2. **A forged or doubled `X-Forwarded-Email`.** Two values of the header must give 403, not the first or
   last value. Task 2 tests it. After W2 deploys, check by hand that oauth2-proxy replaces a header the
   client sends: Task 6, Step 4.
3. **Path tricks into `/admin`.** `/admin` (no slash), `/x/../admin/` and `/%2e%2e/admin/` must never give a
   non-admin a 200. Task 2 tests all three.
4. **The group file's in-between states.** The sync writes an empty file before its first run, so for a
   moment everyone is unknown. An empty file gives 403. A missing or unreadable file gives 503, never a
   pass. Task 2 tests both.
5. **The web OPA's write protection being dropped silently.** If `--authorization=basic` or the authz file
   goes missing, the API is writable again and nothing visibly breaks. Task 3 unit-tests the policy, Task 4's
   Postman check expects a `PUT` to get 401 in compose, and Task 5's render check asserts the flag.

---

### Task 1: The group lookup

**Files:**
- Create: `web/go.mod` (module `github.com/kemley76/vt-cs-capstone/web`, `go 1.25.4`, no dependencies)
- Create: `web/groups.go`
- Test: `web/groups_test.go`

**Interfaces:**
- Produces: `func groupsOf(groupFile, email string) ([]string, error)` in package `main`. It reads the file
  on every call (it's a few KB, and the sync replaces it by rename). It returns the groups listing `email`,
  compared case-insensitively, sorted, or `nil` if there are none. It returns an error only when the file
  can't be read.

- [x] **Step 1: Branch**

```bash
git switch feat/sample-connectors-on-discovery && git switch -c feat/web-server
rm -r trino/identity/cmd/web-server   # the user's superseded draft; untracked, so nothing to commit
```

  `compose.yaml`'s uncommitted draft carries over to the branch. Leave it until Task 4.

  Done by moving the draft out of the repo rather than `rm -r`, because the session's permissions block
  irreversible deletes. The repo ends up the same.

- [x] **Step 2: Write the failing tests** in `web/groups_test.go`. Each writes a temp file with
  `os.WriteFile(filepath.Join(t.TempDir(), "group.txt"), ...)`.
  - `TestGroupsOfFindsEveryGroup`: the file `"Administrators:admin@example.com\nTeachers:admin@example.com,teacher@example.com\n"`.
    - `admin@example.com` → `[]string{"Administrators", "Teachers"}`;
    - `teacher@example.com` → `[]string{"Teachers"}`.
  - `TestGroupsOfIgnoresEmailCase`: the file `"Teachers:Teacher@Example.com\n"`. `teacher@example.COM` → `[]string{"Teachers"}`.
  - `TestGroupsOfReadsTrinoFormat`: the file `"# Administrators:b@x.com\n\nAnalysts: a@x.com , b@x.com \nnot a group line\n"`.
    - `b@x.com` → `[]string{"Analysts"}`. The comment line doesn't count, and the line without `:` is skipped.
  - `TestGroupsOfUnknownEmail`: `nobody@x.com` → `nil` with no error. The same for an empty file.
  - `TestGroupsOfEmptyEmail`: the file `"Teachers:\nAnalysts:a@x.com,,\n"`. `""` → `nil`, because empty members never match.
  - `TestGroupsOfMissingFile`: a path that doesn't exist → a non-nil error.

- [x] **Step 3: Run them and see them fail**

Run: `DOCKER_CONTEXT=default docker run --rm -v "$PWD/web:/src" -w /src golang:1.27.3 go test ./...`
Expected: FAIL, `undefined: groupsOf`.

- [x] **Step 4: Implement `groupsOf`** in `web/groups.go`. Parse it the way Trino reads the file:
  - split each line at the first `:`;
  - split the members at `,`;
  - trim spaces from names and members;
  - skip blank lines and lines starting with `#`.

  The doc comment should say this is the file `trino/identity/cmd/group-sync` writes.

- [x] **Step 5: Run the tests and see them pass**

Run: the Step 3 command. Expected: `ok`.

- [x] **Step 6: Commit**

```bash
git add web/go.mod web/groups.go web/groups_test.go \
  docs/superpowers/specs/2026-10-31-web-frontend-design.md docs/superpowers/plans/2026-10-31-web-frontend.md
git commit -m "Add the web server's group lookup from Trino's group file"
```

---

### Task 2: The web server

**Files:**
- Create: `web/server.go`, `web/main.go`
- Test: `web/server_test.go`

**Interfaces:**
- Consumes: `groupsOf` (Task 1).
- Produces:
  - `const emailHeader = "X-Forwarded-Email"`;
  - `const adminGroup = "Administrators"`;
  - `type config struct { groupFile, opaURL, staticDir string }`;
  - `func newHandler(cfg config) http.Handler`.
  
  `main` reads the environment:
  - `WEB_HOST` (default `127.0.0.1`) and `WEB_PORT` (default `8000`);
  - `GROUP_FILE` (required: exit 1 with `Error: GROUP_FILE is not set`);
  - `OPA_URL` (default `http://127.0.0.1:8181`);
  - `STATIC_DIR` (default `/srv/www`).

  It listens on `net.JoinHostPort(host, port)` and calls `log.Fatal` if `ListenAndServe` fails.

- [x] **Step 1: Write the failing tests** in `web/server_test.go`. The fixture is a temp dir with:
  - `group.txt` = `"Administrators:admin@example.com\nAnalysts:analyst@example.com\nTeachers:teacher@example.com\n"`;
  - `static/index.html` = `docs home`;
  - `static/admin/index.html` = `admin home`;
  - an empty directory `static/empty/`;
  - a fake OPA (`httptest.NewServer`) that answers `GET /v1/data/trino/rules` with `{"result":{"example_jdbc":["Analysts"]}}` and 404s anything else.

  `TestAccess` is table-driven, with `httptest.NewRecorder` and `newHandler(cfg).ServeHTTP`. Each case is a
  list of header values, then the path, then the expected status and body:

| Header values | Path | Status | Body contains |
|---|---|---|---|
| none | `/` | 403 | |
| `teacher@example.com`, `admin@example.com` (two values) | `/` | 403 | |
| `""` | `/` | 403 | |
| `nobody@example.com` | `/` | 403 | |
| `teacher@example.com` | `/` | 200 | `docs home` |
| `Teacher@Example.com` | `/` | 200 | `docs home` |
| `teacher@example.com` | `/admin/` | 403 | |
| `teacher@example.com` | `/admin` | 301, Location `/admin/` | |
| `teacher@example.com` | `/x/../admin/` | 301, Location `/admin/` | |
| `teacher@example.com` | `/%2e%2e/admin/` | 301 or 403, never 200 | |
| `teacher@example.com` | `/api/admin/rules` | 403 | |
| `teacher@example.com` | `/empty/` | 404 | |
| `admin@example.com` | `/admin/` | 200 | `admin home` |
| none | `/healthz` | 200 | `ok` |

  Then the separate tests:
  - `TestMe`: analyst `/api/me` → 200, JSON equal to `{"email":"analyst@example.com","groups":["Analysts"],"admin":false}`.
    Admin → `"admin":true`.
  - `TestAdminRules`: admin `/api/admin/rules` → 200, `Content-Type: application/json`, JSON equal to `{"rules":{"example_jdbc":["Analysts"]}}`.
  - `TestAdminRulesOPADown`: `opaURL` is a closed server's URL → 502.
  - `TestEmptyGroupFile`: `group.txt` empty → teacher `/` → 403.
  - `TestMissingGroupFile`: `groupFile` doesn't exist → teacher `/` → 503.

- [x] **Step 2: Run them and see them fail**

Run: the Task 1 Step 3 command. Expected: FAIL, `undefined: newHandler`.

- [x] **Step 3: Implement `newHandler`** in `web/server.go`, with an `http.ServeMux` and Go 1.22 patterns:
  - **`GET /healthz`** is unwrapped and writes `ok`.
  - **Every other route** is wrapped in a check that:
    1. reads `r.Header.Values(emailHeader)` and requires exactly one non-empty value (else 403);
    2. calls `groupsOf` (an error is logged and gives 503);
    3. requires at least one group (else 403).
  - **`/admin/` and `/api/admin/`** are additionally wrapped to require `adminGroup` (else 403).
  - **`GET /api/me`** writes the JSON in `TestMe`.
  - **`GET /api/admin/rules`** GETs `cfg.opaURL + "/v1/data/trino/rules"` with a 5s timeout and writes
    `{"rules": <result>}`, using `{}` when `result` is absent. A transport error or non-200 is logged and
    gives 502.
  - **`/` and `/admin/`** serve `http.FileServer` over `cfg.staticDir`. Use a `http.FileSystem` wrapper whose
    `Open` returns `fs.ErrNotExist` for a directory without `index.html`, so no listing is ever served.
    `/admin/` is the same file server, behind the admin check.
  - **Logging:** a 403 logs nothing, since anyone can cause one; a 503 or 502 logs the error.

  `main.go` reads the environment as in Interfaces. Its doc comment says the server trusts
  `X-Forwarded-Email` only because it listens on loopback behind oauth2-proxy, and that `WEB_HOST` must
  never be set in Kubernetes.

- [x] **Step 4: Run the tests and see them pass**

Run: the Task 1 Step 3 command. Expected: `ok`. If `/%2e%2e/admin/` gives something other than 301 or 403,
fix the routing, not the test.

  Done that way: with only the routing above, a teacher got `admin home` from `/%2e%2e/admin/` and `/admin%2F`,
  because ServeMux matches the escaped path and the file server opens the decoded one. A `canonical` wrapper in
  front of the mux redirects (301) any path that isn't clean, and routes the rest on the decoded path. An extra
  table row pins `/admin%2F` → 403. ServeMux's own redirects are 307 on Go 1.27.3, so `/admin` has an explicit
  301 route.

- [x] **Step 5: Commit**

```bash
git add web/server.go web/main.go web/server_test.go
git commit -m "Serve docs to anyone with a group and admin pages to Administrators"
```

---

### Task 3: The web OPA's read-only API

**Files:**
- Create: `helm/opa-web/authz.rego`
- Test: `helm/opa-web/tests/authz_test.rego`
- Modify: `helm/.helmignore` (add `opa-web/tests/`), `justfile` (`test-opa`), `.github/workflows/build-and-test.yaml` (the OPA step)

**Interfaces:**
- Produces: `package system.authz` with `default allow := false`. It allows only `GET` and `POST` on paths
  whose segments start `["v1", "data"]`, exactly as in the spec. OPA consults it when run with
  `--authorization=basic`; Tasks 4 and 5 load it from `helm/opa-web/`.

- [x] **Step 1: Write the failing tests** in `helm/opa-web/tests/authz_test.rego` (`package system.authz_test`,
  `import data.system.authz`). Each test is `authz.allow with input as {"method": M, "path": P}`:
  - allowed:
    - `POST ["v1","data","trino","allow"]`;
    - `POST ["v1","data","trino","batchColumnMasks"]`;
    - `GET ["v1","data","trino","rules"]`;
  - denied:
    - `PUT ["v1","policies","policy","policy.rego"]`;
    - `DELETE ["v1","policies","x"]`;
    - `GET ["v1","policies"]`;
    - `PUT ["v1","data","trino","x"]`;
    - `PATCH ["v1","data","trino"]`;
    - `DELETE ["v1","data","trino"]`;
    - `POST ["v1","query"]`;
    - `POST ["v1","compile"]`;
    - `GET ["health"]`.

- [x] **Step 2: Run them and see them fail**

Run: `DOCKER_CONTEXT=default docker run --rm -v "$PWD/helm/opa-web:/authz:ro" openpolicyagent/opa:1.21.2-static test /authz -v`
Expected: FAIL. With no policy, the allow tests are undefined.

- [x] **Step 3: Write `helm/opa-web/authz.rego`.** Its comment says:
  - it's for the web pod's OPA only, not Trino's;
  - it keeps the API to reading documents and asking for decisions;
  - without it, OPA accepts unauthenticated writes that replace the policy.

- [x] **Step 4: Run the tests and see them pass.** Run the Step 2 command. Expected: `PASS: 12/12`.

- [x] **Step 5: Add the run to `just test-opa` and to CI's "Run the OPA policy tests" step.** It's the
  Step 2 command, as a third line after the two existing rules runs. Run `just test-opa`. Expected: all
  three pass.

  CI runs the two rules files in a `for` loop, so the third run is a separate line after it.

- [x] **Step 6: Commit**

```bash
git add helm/opa-web helm/.helmignore justfile .github/workflows/build-and-test.yaml
git commit -m "Add a read-only authorization policy for the web server's OPA"
```

---

### Task 4: The image, compose and the integration tests

**Files:**
- Create: `web/Dockerfile`, `web/static/index.html`, `web/static/admin/index.html`
- Modify: `compose.yaml` (replace the user's draft `web` service), `justfile` (`test-go`),
  `.github/workflows/build-and-test.yaml` (the Go step), `README.md`
- Create: `postman/collections/Integration Tests/Web/.resources/definition.yaml` (`$kind: collection`, `order: 5000`) and the requests below
- Test: the Postman `Web` folder

**Interfaces:**
- Consumes:
  - the server's environment (Task 2);
  - `helm/opa-web/authz.rego` (Task 3);
  - the compose volume `trino-groups` and the service `trino-group-sync`;
  - the Postman environment's `TEACHER_EMAIL`, `ANALYST_EMAIL` and `ADMIN_EMAIL`.
- Produces:
  - **the image:** the server at `/usr/local/bin/web`, run as `nobody`, with `web/static/` at `/srv/www`. Task 6's CI builds it from `./web`.
  - **compose:** services `web` (`localhost:8000`) and `web-opa` (`localhost:8182`).

- [x] **Step 1: Write `web/Dockerfile`.** It follows `trino/identity/Dockerfile`:
  - a `golang:1.27.3` stage that runs `go test ./...` and builds `CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o /out/web .`;
  - then `alpine:3.24.2` (kept, not distroless, because the Kubernetes liveness probe runs `wget`);
  - `COPY static/ /srv/www/`, `USER nobody`, `ENTRYPOINT ["web"]`.
  
  The comment on the `static/` copy says the React build will replace it.

- [x] **Step 2: Write the placeholder pages.** `web/static/index.html` has the title and heading
  `Documentation`, plus the line "Documentation is coming soon." `web/static/admin/index.html` has the
  title and heading `Admin`, and a link to `/api/admin/rules`.

- [x] **Step 3: Replace the draft `web` service in `compose.yaml` and add `web-opa`.**

```yaml
  # The docs and admin website (web/). Kubernetes puts oauth2-proxy in front of it; here there is none, so
  # send X-Forwarded-Email yourself (the tests do, and a browser extension can).
  web:
    build: ./web
    environment:
      # Kubernetes keeps the 127.0.0.1 default, which is what makes the email header trustworthy there.
      WEB_HOST: 0.0.0.0
      GROUP_FILE: /groups/group.txt
      OPA_URL: http://web-opa:8181
    ports:
      - 8000:8000
    volumes:
      - trino-groups:/groups:ro
    depends_on:
      trino-group-sync:
        condition: service_healthy
      web-opa:
        condition: service_started

  # The web server's own OPA, run as in Kubernetes: the same policy and rules as Trino's, and a read-only API.
  web-opa:
    image: openpolicyagent/opa:1.21.2-static
    ports:
      - 8182:8181 # Only for the test that it refuses writes.
    volumes:
      - ./helm/opa:/policy:ro
      - ./opa:/rules:ro
      - ./helm/opa-web:/authz:ro
    command: run --server --addr=0.0.0.0:8181 --authorization=basic /policy /rules /authz
```

- [x] **Step 4: Add the Postman requests** under `Web/`. Copy the shape of
  `Masked Columns/Query Model as Teacher.request.yaml`, with `auth` omitted and the header sent as:

```yaml
headers:
  - key: X-Forwarded-Email
    value: "{{TEACHER_EMAIL}}"
```

  If the CLI rejects that key, check Postman's v3 YAML format for request headers and use its spelling.
  Each request's `description` names what it proves, and each `pm.test` checks:

| order | Request | Method and URL | Header | Checks |
|---|---|---|---|---|
| 1000 | Docs without email | `GET localhost:8000/` | none | status 403 |
| 2000 | Docs as unknown user | `GET localhost:8000/` | `nobody@example.com` | status 403 |
| 3000 | Docs as Teacher | `GET localhost:8000/` | `{{TEACHER_EMAIL}}` | status 200, body includes `Documentation` |
| 4000 | Admin page as Teacher | `GET localhost:8000/admin/` | `{{TEACHER_EMAIL}}` | status 403 |
| 5000 | Admin page as Admin | `GET localhost:8000/admin/` | `{{ADMIN_EMAIL}}` | status 200, body includes `Admin` |
| 6000 | Me as Analyst | `GET localhost:8000/api/me` | `{{ANALYST_EMAIL}}` | status 200, `groups` eql `["Analysts"]`, `admin` false |
| 7000 | Rules as Teacher | `GET localhost:8000/api/admin/rules` | `{{TEACHER_EMAIL}}` | status 403 |
| 8000 | Rules as Admin | `GET localhost:8000/api/admin/rules` | `{{ADMIN_EMAIL}}` | status 200, `rules["example_jdbc.public.students.email"]` eql `["Analysts"]` (from `opa/rules.rego`) |
| 9000 | Web OPA refuses writes | `PUT localhost:8182/v1/policies/test`, raw body `package test` | none | status 401 |

- [x] **Step 5: Add `web/` to `just test-go` and CI's Go step.** Add the same `docker run` with
  `-v "$PWD/web:/src"`, after the identity run. Update both comments to name the web server. Run
  `just test-go`. Expected: both modules `ok`.

- [x] **Step 6: Run the full-stack check.**
  Expected: `0` failed assertions, including the 9 new requests. Then run
  `curl -s -o /dev/null -w '%{http_code}' -H 'X-Forwarded-Email: teacher@example.com' localhost:8000/`
  before the final `down -v`. Expected: `200`.

- [x] **Step 7: Document it.** Add a short README section, "Web frontend", after "Users and roles":
  - who sees what;
  - that sign-in is Google through oauth2-proxy in Kubernetes;
  - that locally it's `localhost:8000`, with the header set by hand, e.g.
    `curl -H 'X-Forwarded-Email: admin@example.com' localhost:8000/admin/`;
  - a link to the spec.

- [x] **Step 8: Commit**

```bash
git add web/Dockerfile web/static compose.yaml justfile .github/workflows/build-and-test.yaml README.md "postman/collections/Integration Tests/Web"
git commit -m "Run the web server in compose and test its access checks"
```

---

### Task 5: The web pod in the Helm chart

**Files:**
- Create: `helm/templates/web.yaml`, `deploy/check-web-render.sh`
- Modify: `helm/values.yaml` (a `web:` block), `deploy/discovery-values.yaml`, `justfile` (`test-helm`), `.github/workflows/build-and-test.yaml` (a render-check step in `unit-tests`)
- Test: `deploy/check-web-render.sh`

**Interfaces:**
- Consumes:
  - `trino.identityImage` (the group sync);
  - `metabase.apiKeySecret`;
  - `trino.opa.policyConfigMap`;
  - `helm/opa-web/authz.rego` (Task 3);
  - the image from Task 4.
- Produces:
  - **values:**
    ```yaml
    web:
      enabled: false
      host: ""              # required when enabled
      ingressAnnotations: {}
      image: {registry: ghcr.io, repository: kemley76/school-data-agg-web, tag: ""}  # tag set by CI
      imagePullSecrets: []
      emailDomains: ["*"]
      oauth2Proxy:
        image: quay.io/oauth2-proxy/oauth2-proxy:v7.15.5
        secretName: web-oauth2-proxy   # keys client-id, client-secret, cookie-secret; created by hand
    ```
  - **resources, all labelled `app.kubernetes.io/component: web`:** Deployment `web`, Service `web`
    (port 80 → 4180), Ingress `web`, NetworkPolicy `web`, ConfigMap `web-opa-authz`.
  - **required-value errors:** `web.host is required when web.enabled is true`, and `web.image.tag is required
    when web.enabled is true (CI sets it)`.

- [x] **Step 1: Branch**

```bash
git switch feat/web-server && git switch -c feat/web-on-discovery
```

- [x] **Step 2: Write the failing render check, `deploy/check-web-render.sh`.** It's bash with
  `set -euo pipefail`, run from the repo root inside `alpine/k8s:1.33.5`. It:
  - runs `helm repo add` for bitnami and trino (as `deploy-prod.yaml` does) and `helm dependency build helm`;
  - renders with `helm template school-data-aggregator helm --namespace school-data-aggregator --set trino.identityImage.tag=t`, plus the arguments below;
  - checks the output with `yq`, printing `FAIL: <what>` and exiting 1 on the first failure, and `web render checks passed` at the end.

  The checks:
  1. With no extra arguments: no document has label `app.kubernetes.io/component: web`.
  2. With `--set web.enabled=true --set web.image.tag=t`: helm fails, and its stderr contains `web.host is required`.
  3. With `-f deploy/discovery-values.yaml --set-file accessPolicy.rules=deploy/opa/rules.rego --set web.image.tag=t --set sampleConnectors.image.tag=t --set trino.image.tag=t`, the Deployment `web` has:
     - the init container `group-sync` with `restartPolicy: Always` and a `startupProbe`;
     - in container `opa`'s args: `--addr=127.0.0.1:8181`, `--authorization=basic`, `--diagnostic-addr=0.0.0.0:8282`;
     - container `opa`'s liveness and readiness probes on port 8282;
     - in container `web`: no env named `WEB_HOST`, and a liveness probe that is `exec`;
     - in container `oauth2-proxy`'s args: `--upstream=http://127.0.0.1:8000`, `--email-domain=*`, `--redirect-url=https://capstone-data-agg-web.discovery.cs.vt.edu/oauth2/callback`;
     - the Service `web` with exactly one port, targetPort 4180;
     - the NetworkPolicy `web` allowing ingress only on port 4180.

  Make `just test-helm` also run it:

```
docker run --rm -v "{{justfile_directory()}}:/workdir" -w /workdir --entrypoint bash alpine/k8s:1.33.5 deploy/check-web-render.sh
```

  It needs `/workdir` writable, because `helm dependency build` writes `helm/charts/`, which is untracked.

- [x] **Step 3: Run it and see it fail.** Run `just test-helm`. Expected: check 2 or 3 fails, because there
  are no web values or template yet.

- [x] **Step 4: Add the `web:` values** (Interfaces), with a comment block that says:
  - what the site is, and that it's off by default;
  - that the group-sync container repeats the coordinator's group sync in `trino.initContainers` (keep the two in step);
  - that `emailDomains` maps to `--email-domain`, where `*` means any Google account, and the web server's group check applies regardless.

  In `deploy/discovery-values.yaml`, add:
  - `web.enabled: true`;
  - `web.host: capstone-data-agg-web.discovery.cs.vt.edu`;
  - `web.imagePullSecrets: [{name: ghcr-pull}]`;
  - `web.ingressAnnotations`, with the same `nginx.ingress.kubernetes.io/whitelist-source-range` as the
    Metabase ingress.
  
  Leave `emailDomains` at the chart default, with a comment that it stays `*` until production data arrives.

- [x] **Step 5: Write `helm/templates/web.yaml`**, gated by `.Values.web.enabled`, with the required-value errors from Interfaces.
  - **The Deployment** has 1 replica and the volumes `groups` (emptyDir), `policies` (ConfigMap `.Values.trino.opa.policyConfigMap`) and `authz` (ConfigMap `web-opa-authz`).
    - **The init container `group-sync`** copies the coordinator's from `helm/values.yaml`: the image from `trino.identityImage`, `command: ["group-sync"]`, `restartPolicy: Always`, the same env, startup probe and securityContext. The exceptions are `METABASE_API_KEY` from `.Values.metabase.apiKeySecret`, and `/groups` mounted read-write.
    - **Container `oauth2-proxy`:**
      - args `--provider=google`, `--http-address=0.0.0.0:4180`, `--upstream=http://127.0.0.1:8000`, `--redirect-url=https://<host>/oauth2/callback`, `--reverse-proxy=true` and `--skip-provider-button=true`;
      - one `--email-domain=<d>` per `emailDomains` entry;
      - env `OAUTH2_PROXY_CLIENT_ID`, `OAUTH2_PROXY_CLIENT_SECRET` and `OAUTH2_PROXY_COOKIE_SECRET` from the Secret's keys `client-id`, `client-secret` and `cookie-secret`;
      - readiness and liveness `httpGet /ping` on 4180;
      - `runAsNonRoot`, `runAsUser: 65532`.
    - **Container `web`:**
      - env `GROUP_FILE=/groups/group.txt`, with `groups` mounted read-only at `/groups`;
      - liveness `exec: ["wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8000/healthz"]`;
      - `runAsUser: 65534`.
      
      The comment says why it listens on loopback and why the probe is `exec`.
    - **Container `opa`:**
      - image `openpolicyagent/opa:1.21.2-static`;
      - args `run --server --addr=127.0.0.1:8181 --diagnostic-addr=0.0.0.0:8282 --authorization=basic --ignore=..* /policies /authz`;
      - probes `httpGet /health` on 8282;
      - resources: requests `cpu: 10m`, `memory: 32Mi`; limit `memory: 128Mi`;
      - `runAsUser: 65532`.
    - **Every container:** `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`.
    - **`imagePullSecrets`** from `.Values.web.imagePullSecrets`.
  - **The Service** is port 80, targetPort 4180, selecting component `web`.
  - **The Ingress** is host `.Values.web.host`, path `/` to Service `web`, with annotations from `.Values.web.ingressAnnotations`.
  - **The NetworkPolicy** selects component `web`, with `policyTypes: [Ingress]` and one ingress rule allowing TCP 4180 from anywhere.
  - **The ConfigMap `web-opa-authz`** is `(.Files.Glob "opa-web/authz.rego").AsConfig`.

- [x] **Step 6: Run the render check and lint.**
  - Run `just test-helm`. Expected: `web render checks passed`, and the existing list check still passes.
  - Run `helm lint helm -f deploy/discovery-values.yaml --set-file accessPolicy.rules=deploy/opa/rules.rego --set trino.image.tag=t --set trino.identityImage.tag=t --set sampleConnectors.image.tag=t --set web.image.tag=t`. Expected: `0 chart(s) failed`.

- [x] **Step 7: Add the render check to CI.** Add a step to `unit-tests`, "Check the web pod's Helm render",
  running the same `docker run` as the justfile, with `$PWD` in place of `{{justfile_directory()}}`.

- [x] **Step 8: Commit**

```bash
git add helm/templates/web.yaml helm/values.yaml deploy/discovery-values.yaml deploy/check-web-render.sh justfile .github/workflows/build-and-test.yaml
git commit -m "Add the web pod to the Helm chart, and turn it on for VT Discovery"
```

  This commit alone would break CI's deploy, because the image tag isn't set yet. It's in the same PR as
  Task 6, which sets it.

  Changes from the steps above, made while implementing:
  - OPA's probes are `tcpSocket` on 8282, not `httpGet /health`. `--authorization=basic` also guards the
    diagnostic listener, so `/health` there answers 401 (tested with OPA 1.21.2) and an `httpGet` probe would
    never pass. `authz.rego` is unchanged. The render check still asserts the probes are on 8282, and that none
    targets 8181.
  - OPA also runs with `--watch`, as Trino's OPA sidecar does, so both pick up changed rules without a restart.
  - The render check copies the chart to a temp directory before `helm dependency build`, so `/workdir` is
    mounted read-only and nothing is written to `helm/charts/`.
  - The pod sets `automountServiceAccountToken: false`, since nothing in it uses the Kubernetes API.

---

### Task 6: Deploy it from CI and document it

**Files:**
- Modify: `.github/workflows/deploy-prod.yaml`, `README.md`, `docs/deployment.md`

**Interfaces:**
- Consumes: the `web:` values and Discovery settings (Task 5), and the image built from `./web` (Task 4).
- Produces:
  - the CI image name `school-data-agg-web`;
  - the before-merge steps for the W2 PR description.

- [x] **Step 1: CI.** In `deploy-prod.yaml`:
  - add env `WEB_IMAGE_NAME: school-data-agg-web`;
  - add `build_and_push ./web "$WEB_IMAGE_NAME"`;
  - add `--set web.image.tag="$IMAGE_TAG"` to the `helm upgrade`.

- [x] **Step 2: Verify.**
  - Run `just test-helm`. Expected: `web render checks passed`.
  - Run the lint from Task 5 Step 6. Expected: `0 chart(s) failed`.
  - Render with the Discovery values, and confirm with `yq` that the web Deployment's images are `ghcr.io/kemley76/school-data-agg-web:t` and `quay.io/oauth2-proxy/oauth2-proxy:v7.15.5`.

- [x] **Step 3: Docs.**
  - **README, "Web frontend":** add a "Deploying" part listing the manual steps, in order:
    1. create the Google OAuth client in the same Cloud project as Metabase's, with redirect URI `https://capstone-data-agg-web.discovery.cs.vt.edu/oauth2/callback`;
    2. create the Secret:
       ```
       kubectl create secret generic web-oauth2-proxy -n school-data-aggregator \
         --from-literal=client-id=<id> --from-literal=client-secret=<secret> \
         --from-literal=cookie-secret="$(openssl rand -base64 32 | tr -- '+/' '-_')"
       ```
    3. after rotating `metabase-api-key`, also `kubectl rollout restart deployment/web -n school-data-aggregator`.
    
    Also add the log commands for the web pod's containers.
  - **`docs/deployment.md`, a "Web frontend" section:**
    - the `web:` values;
    - that the host must have a valid certificate;
    - that the group sync and OPA sidecars repeat the coordinator's settings;
    - that it's off unless `web.enabled`.

- [x] **Step 4: Write the after-deploy check into the README's "Deploying" part.** Signed in as a
  non-admin, with the oauth2-proxy session cookie copied from the browser, run
  `curl -H 'X-Forwarded-Email: admin@example.com' --cookie '_oauth2_proxy=<cookie>' https://capstone-data-agg-web.discovery.cs.vt.edu/admin/`.
  Expected: 403. That shows oauth2-proxy replaced the forged header.

  Changed while implementing: `admin@example.com` is only the compose admin and has no group in production, so
  a 403 for it would prove nothing. The README's check signs in as someone in a group other than
  Administrators, first sends the cookie alone to `/` (expected 200, or the check is redone), then forges a real
  Administrator's email (`<administrator-email>`) on `/admin/` (expected 403). A 200 means scaling `web` to zero.

  After the whole-branch review: the README's "Metabase API key" section names the web pod as a third user of
  the key and restarts `deployment/web` after a rotation (a group sync that can't read Metabase keeps its last
  file, so an unrestarted web pod would serve stale groups), and the check copies every `_oauth2_proxy*` cookie,
  since a long session is split across several.

- [x] **Step 5: Commit**

```bash
git add .github/workflows/deploy-prod.yaml README.md docs/deployment.md
git commit -m "Run the web frontend on VT Discovery"
```

- [x] **Step 6: Draft the PR descriptions** for W1 and W2 in the scratchpad. Use the stack's format: "Part N
  of M", the stack list, what it adds, and the manual steps. W1 has none. W2 has Step 3's steps 1 and 2,
  plus Step 4's check after deploy. Don't push or open them unless the user asks.
