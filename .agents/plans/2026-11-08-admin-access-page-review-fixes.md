# Admin Access Page: Review Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the web admin page's "who can read what" view trustworthy: show every Trino catalog and every
rule, say which rule decided each cell, flag rules and Metabase connections that look wrong, show how fresh
the data is, and never show a failed lookup as an answer.

**Architecture:** The Metabase sync (`trino/identity/cmd/metabase-sync`) writes a richer schema file (Metabase's
Trino connections plus their tables) and a new status file. The web server (`web/`) combines those with the
deployment's catalog names, the group file and its OPA's decisions (now asked in parallel, with a new
`deciding_keys` rule in `policy.rego` for explanations), computes warnings, and returns one document the Vue
admin page renders.

**Tech Stack:** Go 1.25+ (two modules: `trino/identity`, `web`), Rego (OPA 1.21.2), Helm, docker compose,
Vue 3 + Vite, Postman CLI integration tests.

**Spec:** No separate spec file. The design is the "Design" section below, agreed in the 2026-11-07/08 review
discussion of branch `feat/web-vue-header`.

## Design

Decisions from the review, by review item:

- **Coverage (review #1, discussion).** The page shows every catalog in the union of: the deployment's Trino
  catalogs (`TRINO_CATALOGS`, names only; catalog properties hold passwords and must never reach the web
  pod), catalogs of Metabase's Trino connections, and catalogs named by rules. Every catalog shows its rules,
  not only catalogs Metabase lacks. Each table and column row shows the rule key that decided it, from OPA.
  Catalog- and schema-level rules are annotated "also covers tables added later".
- **Duplicate connections (review #2).** No merging. When two or more Metabase connections use one catalog, the
  catalog lists them together with a clear warning. Columns shown come from the lowest-ID connection (current
  behaviour), and the warning says so.
- **Freshness (review #3).** The web pod's sync writes a status file: last success and last error for the
  group file and the schema file, and the interval. The schema file records each Metabase connection's last
  completed Metabase scan. The page shows all three and warns when a sync is failing or stale. It notes that
  Trino's coordinator syncs its own copy with the same settings.
- **Dockerfile (review #4).** Delete the commented-out `# RUN go test ./...`; CI runs the tests.
- **Parallel OPA queries (review #5).** Bounded concurrency and an overall deadline.
- **Node image (review #6).** Pin an exact version.
- **Naming and connection check (review #7).** The web container's link setting becomes `METABASE_LINK_URL`
  (`web.metabaseLinkUrl` in values). The sync checks each Metabase Trino connection's host:port against the
  reverse proxy's address, derived from a new Helm value. Connections that bypass the proxy are warned about
  and their tables aren't listed. A rules document not in the standard `{key: [groups]}` shape shows a banner
  instead of breaking the page.
- **Compose exposure (review #8).** Compose publishes the web port on 127.0.0.1 only. Kubernetes already listens
  on loopback behind oauth2-proxy.
- **Failures.** Each cell has a fourth state, `error`, never shown as ✓ or –. A banner counts failed lookups.

## Global Constraints

- Catalog properties files never go to the web pod; only catalog names do (`TRINO_CATALOGS`).
- The Metabase sync only reads from Metabase (GET requests only).
- OPA stays the source of truth: the web server never decides access from the rules itself. Warnings may
  compare the rule lists, but which key applies to a path comes from OPA's `deciding_keys`.
- `deciding_keys` lives in `helm/opa/policy.rego` (Trino's OPA loads it too, harmlessly), not in a web-only
  file, so a custom policy without `most_specific_key` still compiles in the web pod.
- Image versions are exact, like the repo's others (`golang:1.27.3`, `alpine:3.24.2`, `opa:1.21.2-static`).
- Comment style: match the repo's (plain sentences explaining why; British/plain English as in existing files).
- Run tests with `just test-go`, `just test-opa`, `just test-helm`; integration tests with `just test` against
  `just compose-up`.

## Review Focus

1. Sync image and web image at different versions (they have separate tags): a web server reading a schema
   file in the old format must report it, not show an empty page. Test in Task 6.
2. Metabase stores `details.port` as a number when set by API (`setup.sh`) but may store a string when set in
   the UI: the proxy check must accept `9090` and `"9090"`. Test in Task 2.
3. A rule key with more than four dot-separated parts (a quoted identifier containing `.`): its level is
   "column" and the page doesn't crash. Test in Task 8.
4. OPA hangs: the request finishes at the overall deadline with `error` cells and a warning, not a timeout.
   Test in Task 7.
5. A rule group spelled with different case from Metabase (`analysts`): the policy is case-sensitive, so it's
   an unknown-group warning. Test in Task 8.

---

### Task 0: Commit the reviewed work

The branch has uncommitted changes (the work this plan reviews). **Ask the user before committing.**

- [ ] **Step 1:** With the user's go-ahead, run `just test-go && just test-opa && just test-helm`, expect all pass,
  then commit the current working tree as "Add the admin page's table of who can read each column".

---

### Task 1: Small fixes (Dockerfile, Node pin, compose port, link env name)

**Files:**
- Modify: `web/Dockerfile` (delete line `# RUN go test ./...`; pin `FROM node:…`)
- Modify: `compose.yaml` (web service: `ports: - 127.0.0.1:8000:8000`; `METABASE_URL` → `METABASE_LINK_URL`)
- Modify: `web/main.go`, `web/server.go`, `web/server_test.go` (field `metabaseURL` → `metabaseLinkURL`, env
  `METABASE_LINK_URL`; JSON key `metabaseUrl` in `/api/config` stays, the frontend reads it)
- Modify: `helm/values.yaml`, `deploy/discovery-values.yaml`, `helm/templates/web.yaml` (`web.metabaseUrl` →
  `web.metabaseLinkUrl`, env `METABASE_LINK_URL`), `docs/deployment.md` if it names the value

- [ ] **Step 1: Pin Node.** Find the newest exact `node:22.<minor>.<patch>-alpine3.24` tag published at least two
  weeks ago (`docker buildx imagetools inspect node:22-alpine3.24` shows what the floating tag points at). Use
  it in `web/Dockerfile`.
- [ ] **Step 2: Apply the renames, the port binding and the Dockerfile line deletion.**
- [ ] **Step 3: Verify.** `just test-go` passes; `just test-helm` passes; `docker compose build web` succeeds;
  `git grep -n 'METABASE_URL' web helm/templates/web.yaml` shows no web-server use.
- [ ] **Step 4: Commit** "Pin the web image's Node, publish the web port on localhost, rename METABASE_LINK_URL".

---

### Task 2: Metabase client: connection address and last scans

**Files:**
- Modify: `trino/identity/metabase/metabase.go`
- Test: `trino/identity/metabase/metabase_test.go`

**Interfaces:**
- Produces:
  - `type Database struct { ID int; Name string; Engine string; Catalog string; Address string }`, where
    `Address` is `details.host + ":" + details.port` (empty if either is missing).
  - `func (c *Client) LastScans() (map[int]time.Time, error)`: for each database ID, the `ended_at` of its
    newest successful full sync task.

- [ ] **Step 1: Check Metabase's task API.** `just compose-up`, then with the compose API key
  (`docker compose exec metabase-sync cat /shared/key/metabase-api-key` or the volume):
  `curl -s -H "X-API-Key: $KEY" 'localhost:8080/api/task/?limit=20' | jq` and
  `curl -s -H "X-API-Key: $KEY" 'localhost:8080/api/task/?task=sync&limit=20' | jq '.data | length'`.
  Record in a comment on `LastScans`: the response shape, the task name of a full sync (expected `"sync"`),
  the success field (expected `status == "success"`) and whether the `task` filter works. Use the filter if it
  works, otherwise `?limit=1000` and filter client-side. If `/api/task` doesn't exist in v0.63, stop and tell
  the user.
- [ ] **Step 2: Write failing tests.** Extend `databasesJson` in `metabase_test.go` with `"name"` and with
  database 1 `"port": 9090` and a third Trino database with `"host": "localhost", "port": "9090"`.
  - `TestDatabases`: want `Address: "trino-reverse-proxy:9090"` for 1, `"localhost:9090"` for the string port,
    `""` for the postgres one without a port, and `Name` set.
  - `TestLastScans`: fake `/api/task/` with two successful `sync` tasks for db 1 (older and newer), one failed
    `sync` for db 1 that is newest, one `sync-fields` task for db 3, and one successful `sync` for db 3. Want
    `{1: <newer success>, 3: <its sync>}`.
- [ ] **Step 3: Run** `cd trino/identity && go test ./metabase/` — expect FAIL (unknown fields/method).
- [ ] **Step 4: Implement.** Decode `details.port` as `json.RawMessage` and accept a number or a numeric string.
- [ ] **Step 5: Run** `just test-go` — expect PASS.
- [ ] **Step 6: Commit** "Read Metabase connections' addresses and last scans".

---

### Task 3: Metabase sync: schema file with connections

**Files:**
- Modify: `trino/identity/cmd/metabase-sync/schema.go`, `schema_test.go`, `main.go`
- Modify: `helm/values.yaml` (new `metabase.reverseProxyPort: 9090`), `helm/templates/metabase-deployment.yaml`
  (proxy env `REVERSE_PROXY_PORT` from it), `helm/templates/web.yaml` (sync env `TRINO_PROXY_ADDRESSES`),
  `compose.yaml` (sync env), `deploy/check-web-render.sh`

**Interfaces:**
- Consumes: `metabase.Database.Address`, `Client.LastScans()` (Task 2).
- Produces the schema file format, read by Task 6:

```json
{
  "connections": [
    {"id": 1, "name": "trino", "catalog": "example_jdbc", "address": "trino-reverse-proxy:9090",
     "viaProxy": true, "lastScan": "2026-11-08T10:00:00Z"}
  ],
  "catalogs": {"example_jdbc": {"public": {"students": [{"name": "student_id", "type": "bigint"}]}}}
}
```

  `connections` lists every Starburst-engine database, sorted by ID (catalog may be `""`; `lastScan` omitted
  if unknown). `catalogs` holds tables only from connections with `viaProxy` true and a catalog; for a table
  two such connections share, the lower ID wins (unchanged).
- Go: `type schemaFile struct { Connections []connection; Catalogs map[string]map[string]map[string][]column }`,
  `toSchema(databases []metabase.Database, tables map[int][]metabase.Table, lastScans map[int]time.Time,
  proxyAddresses []string) schemaFile`. `syncedFile.syncOnce` becomes `func(client *metabase.Client) error` so
  main can close over the path and the addresses.
- Env: `TRINO_PROXY_ADDRESSES`, comma-separated host:port list, required when `SCHEMA_FILE` is set (exit 1
  with a message otherwise).

- [ ] **Step 1: Write failing tests** in `schema_test.go`:
  - `TestToSchema`: databases 1 (`starburst`, `example_jdbc`, address `127.0.0.1:9090`), 2 (postgres), 3
    (`starburst`, no catalog, via proxy), 4 (`starburst`, `openapi`, `trino:8080`, bypassing), 5 (`starburst`,
    `example_jdbc`, `localhost:9090`); proxy addresses `["127.0.0.1:9090", "localhost:9090"]`; lastScans
    `{1: t}`. Want connections 1, 3, 4, 5 (not 2) with `viaProxy` true, true, false, true and only 1 with
    `lastScan`; catalogs has `example_jdbc` (1's columns win for the shared table, 5's extra table present) and
    no `openapi`.
  - `TestSyncSchemaOnce`: update `wantSchemaFile` to the new format.
  - `TestSchemaLastScansFailureIsNotFatal`: `/api/task/` answers 500; the file is still written, without
    `lastScan`, and the run returns nil (it logs instead).
- [ ] **Step 2: Run** `cd trino/identity && go test ./cmd/metabase-sync/` — expect FAIL.
- [ ] **Step 3: Implement** `toSchema`, the closure-based `syncedFile`, the env check in `main`.
- [ ] **Step 4: Run** `just test-go` — expect PASS.
- [ ] **Step 5: Wire the address.** Helm: `metabase.reverseProxyPort: 9090` in `helm/values.yaml`; the proxy
  container gets `REVERSE_PROXY_PORT` from it; the web pod's sync gets
  `TRINO_PROXY_ADDRESSES: "127.0.0.1:<port>,localhost:<port>"` (Metabase runs in the proxy's pod, so either
  loopback spelling is the proxy). Compose: `TRINO_PROXY_ADDRESSES: trino-reverse-proxy:9090` on
  `metabase-sync`. Add to `deploy/check-web-render.sh`: "the web pod's TRINO_PROXY_ADDRESSES uses the proxy's
  REVERSE_PROXY_PORT" (compare the rendered env values).
- [ ] **Step 6: Verify** `just test-helm` passes, and `just compose-up` then
  `docker compose exec web cat /groups/schema.json | jq .connections` shows the `trino` connection with
  `viaProxy: true` and a `lastScan`.
- [ ] **Step 7: Commit** "Record Metabase's Trino connections in the schema file, and whether they use the proxy".

---

### Task 4: Metabase sync: status file

**Files:**
- Modify: `trino/identity/cmd/metabase-sync/main.go`, `main_test.go`
- Modify: `helm/templates/web.yaml` (sync and web container env `STATUS_FILE: /groups/status.json`),
  `compose.yaml` (same on `metabase-sync` and `web`), `deploy/check-web-render.sh` (same STATUS_FILE in both,
  like the SCHEMA_FILE check)

**Interfaces:**
- Produces the status file, read by Task 6, rewritten after every loop (no `writeIfChanged`; reuse its
  write-and-rename part as `writeFile(path, contents string) error`):

```json
{"intervalSeconds": 30,
 "files": {"group":  {"lastSuccess": "2026-11-08T10:00:30Z"},
           "schema": {"lastSuccess": "2026-11-08T09:58:00Z", "lastError": "GET /api/database: invalid status code: 401",
                      "lastErrorAt": "2026-11-08T10:00:30Z"}}}
```

  A success clears `lastError`/`lastErrorAt`. Keys are `group` and `schema`, present only for files the sync
  writes. `STATUS_FILE` is optional; unset means no status file (the coordinator's sync).
- Go: `syncedFile` gains `name string`; `type fileStatus struct { LastSuccess *time.Time; LastError string;
  LastErrorAt *time.Time }`; `type syncStatus struct { IntervalSeconds int; Files map[string]*fileStatus }`;
  `func (s *syncStatus) record(name string, err error, at time.Time)`; `func runOnce(client *metabase.Client,
  files []syncedFile, status *syncStatus, now time.Time)`.

- [ ] **Step 1: Write failing tests** in `main_test.go`:
  - `TestStatusRecord`: success sets `LastSuccess`; a failure after it keeps `LastSuccess` and sets the error;
    a later success clears the error.
  - `TestRunOnceWritesStatus`: two files, one failing (fake Metabase 500 on `/api/database`); the status file
    JSON has `group.lastSuccess`, `schema.lastError` and `intervalSeconds`, mode 0644 (`checkFile` pattern).
- [ ] **Step 2: Run** `go test ./cmd/metabase-sync/` — expect FAIL.
- [ ] **Step 3: Implement**, and wire `STATUS_FILE` in `main`.
- [ ] **Step 4: Run** `just test-go` and `just test-helm` — expect PASS.
- [ ] **Step 5: Commit** "Write the Metabase sync's status to a file for the admin page".

---

### Task 5: Policy: `deciding_keys`

**Files:**
- Modify: `helm/opa/policy.rego`
- Test: a new test file in `helm/opa/tests/` following the existing tests' style (they run with both
  `opa/` and `deploy/opa/` rules, so override `rules` with `with`)

**Interfaces:**
- Produces: `data.trino.deciding_keys`, input `{"paths": [["example_jdbc"], ["example_jdbc","public","students","email"], ...]}`,
  result an object from each path joined with `.` to the rules key that decides it, using
  `most_specific_key`. Paths no key covers are absent. Comment: for the web admin page only; Trino never asks.

- [ ] **Step 1: Write failing tests** with `rules := {"c": ["A"], "c.s.t": ["A", "B"], "c.s.t.col": ["A"]}`:
  `c.s.t.col` → `c.s.t.col`; `c.s.t.other` → `c.s.t`; `c.s.u` → `c`; `c.s` → `c`; `d.s.t` absent;
  empty `paths` → `{}`.
- [ ] **Step 2: Run** `just test-opa` — expect FAIL.
- [ ] **Step 3: Implement** the rule (one comprehension over `input.paths`).
- [ ] **Step 4: Run** `just test-opa` — expect PASS.
- [ ] **Step 5: Commit** "Let the web OPA say which rule decides a path".

---

### Task 6: Web server inputs: schema v2, status file, catalog names

**Files:**
- Modify: `web/access.go` (move file reading to a new `web/inputs.go`), `web/main.go`, `web/server.go`
- Test: `web/inputs_test.go`
- Modify: `helm/templates/web.yaml`, `compose.yaml`, `deploy/check-web-render.sh`
- Create: `deploy/check-compose-catalogs.sh`; add it to `.github/workflows/build-and-test.yaml` unit-tests job
  and `just test-helm`

**Interfaces:**
- Produces (web package):
  - `type schemaFile struct { Connections []metabaseConnection; Catalogs map[string]map[string]map[string][]schemaColumn }`
    and `type metabaseConnection struct { ID int; Name, Catalog, Address string; ViaProxy bool; LastScan *time.Time }`
    (JSON as in Task 3).
  - `func readSchema(path string) (schemaFile, error)`: missing file or empty path → empty value, nil error;
    a file without a top-level `"catalogs"` key → error `"<path> is in an older format: update the Metabase
    sync image"`.
  - `type syncStatus` mirroring Task 4's JSON; `func readStatus(path string) (*syncStatus, error)`: missing
    file or empty path → nil, nil.
  - `config` gains `statusFile string` (`STATUS_FILE`) and `trinoCatalogs []string` (`TRINO_CATALOGS`,
    comma-separated, trimmed, sorted; unset → nil, meaning unknown).

- [ ] **Step 1: Write failing tests** in `web/inputs_test.go`: `TestReadSchemaV2`, `TestReadSchemaMissing`,
  `TestReadSchemaOldFormat` (`{"example_jdbc": {...}}` → error mentioning "older format"),
  `TestReadStatus`, `TestReadStatusMissing`, `TestTrinoCatalogsEnv` (`" openapi,example_jdbc "` →
  `["example_jdbc", "openapi"]`; unset → nil).
- [ ] **Step 2: Run** `cd web && go test ./...` — expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `just test-go` — expect PASS.
- [ ] **Step 5: Wire the catalog names.** `helm/templates/web.yaml`: web container env `TRINO_CATALOGS` =
  `keys .Values.trino.catalogs | sortAlpha | join ","` (Helm merges the Trino chart's defaults in, and a
  catalog set to null drops out). `deploy/check-web-render.sh`: TRINO_CATALOGS equals the data keys, minus
  `.properties`, of the Trino chart's catalog ConfigMap (rendered from the chart's
  `templates/configmap-catalog.yaml`; find its name in the render). `compose.yaml`: web env
  `TRINO_CATALOGS: example_jdbc,openapi`. `deploy/check-compose-catalogs.sh`: fails unless that value equals
  the basenames of `trino/catalog/*.properties`.
- [ ] **Step 6: Verify** `just test-helm` and `bash deploy/check-compose-catalogs.sh` pass; temporarily add a
  catalog file to confirm the compose check fails, then remove it.
- [ ] **Step 7: Commit** "Give the web server the schema file's connections, the sync status and Trino's catalog names".

---

### Task 7: Web server: per-cell access with states, explanations and parallel queries

**Files:**
- Modify: `web/access.go`
- Test: `web/access_test.go` (move the access tests out of `server_test.go`; extend `fakeOPA` with
  `deciding_keys`, an optional delay, and an optional failure for one group)

**Interfaces:**
- Consumes: `schemaFile` (Task 6), `data.trino.deciding_keys` (Task 5).
- Produces:
  - `type cell struct { State string; Error string }` with JSON `{"state": "read"|"masked"|"denied"|"error", "error": "..."}`
    (`masked` only on columns; `error` omitted when empty).
  - `type tableAccess struct { Catalog, Schema, Name, DecidedBy string; Access map[string]cell; Columns []columnAccess }`,
    `type columnAccess struct { Name, Type, DecidedBy string; Access map[string]cell }` (JSON camelCase:
    `decidedBy`, `access`). `DecidedBy` is `""` when no key covers the path or explanations are unavailable.
  - `func access(ctx context.Context, o opa, groups []string, catalogs map[string]map[string]map[string][]schemaColumn, decided map[string]string) (tables []tableAccess, failures int)`;
    `DecidedBy` is looked up in `decided` by the path joined with `.` (nil map → all empty).
  - `func (o opa) decidingKeys(ctx context.Context, paths [][]string) (map[string]string, bool, error)`;
    `bool` is false when the policy has no `deciding_keys` (a custom policy). The handler (Task 8) calls it
    once, before `access`, with every table and column path plus every rule key's parent path; its failure
    counts as one OPA failure and `decided` is nil.
  - `func schemaPaths(catalogs map[string]map[string]map[string][]schemaColumn) [][]string`: every table and
    column path, for that call.
  - Constants: `opaConcurrency = 8` (requests in flight), `accessTimeout = 20 * time.Second` (applied by the
    handler with `context.WithTimeout` around both calls; `access` takes the context).
- Rules: a failed `canSelect` makes that group's table cell and all its column cells `error`; a failed
  `maskedColumns` makes that group's column cells `error` for the tables it can read; a denied table makes
  its columns `denied`. `failures` counts failed OPA requests.

- [ ] **Step 1: Write failing tests:**
  - `TestAccessStates`: with `testSchema` (Task 6 format): Teachers `students` read, `students.email` masked,
    `staff` denied and `staff.staff_id` denied; Analysts all read; `DecidedBy` from the fake's `deciding_keys`.
  - `TestAccessGroupFailure`: fake OPA fails `allow` for Teachers only: every Teachers cell is `error` with a
    message, Analysts' cells are unaffected, `failures > 0`.
  - `TestAccessDeadline`: fake OPA sleeps 2 s per request; context deadline 200 ms: returns within 1 s, all
    cells `error`.
  - `TestDecidingKeys`: returns the fake's map and true; `TestDecidingKeysCustomPolicy`: fake answers `{}`
    → nil map, false, nil error; `TestAccessWithoutDecided`: `decided` nil → cells still decided,
    `DecidedBy` empty, no failure counted.
  - `TestAccessParallel`: fake counts concurrent requests; max seen is > 1 and ≤ `opaConcurrency`.
- [ ] **Step 2: Run** `cd web && go test ./...` — expect FAIL.
- [ ] **Step 3: Implement** with a semaphore channel and `sync.WaitGroup` (the web module has no dependencies;
  keep it that way).
- [ ] **Step 4: Run** `just test-go` — expect PASS.
- [ ] **Step 5: Commit** "Ask OPA in parallel, explain each cell, and show failed lookups as errors".

---

### Task 8: Web server: warnings and the response document

**Files:**
- Create: `web/warnings.go`, `web/warnings_test.go`
- Modify: `web/server.go` (`adminRules` assembles the response), `web/server_test.go` (`TestAdminRules`)

**Interfaces:**
- Consumes: Tasks 6 and 7.
- Produces `type warning struct { Severity, Kind, Message, Catalog, Key string }` (JSON camelCase, empty
  `catalog`/`key` omitted; severity `"warning"` or `"note"`) and
  `func findWarnings(in warningInput) []warning`, sorted by catalog, then kind, then key, where:

```go
type warningInput struct {
	rules         map[string][]string // nil when rulesCustom
	rulesCustom   bool
	parentKeys    map[string]string // rule key → deciding key of its parent path, from OPA ("" if none)
	groups        []string          // the page's groups (pageGroups)
	fileGroups    []string          // groupNames(groupFile)
	trinoCatalogs []string          // nil = unknown: skip catalog-existence checks
	schema        schemaFile
	status        *syncStatus // nil = no status file
	now           time.Time
	opaFailures   int
}
```

  Kinds (constants), each with its condition:

  | Kind | Severity | Condition |
  |---|---|---|
  | `sync-failing` | warning | a status file entry has `lastError`, or no `lastSuccess` |
  | `sync-stale` | warning | `now - lastSuccess > 3 × intervalSeconds` |
  | `sync-status-unknown` | note | `status` is nil |
  | `rules-custom` | warning | `rulesCustom`: rule checks and explanations skipped |
  | `opa-failures` | warning | `opaFailures > 0`: "N lookups failed; cells marked ⚠ are unknown" |
  | `catalog-not-in-metabase` | warning | in `trinoCatalogs` (not `system`), no `viaProxy` connection |
  | `catalog-not-in-trino` | warning | a `viaProxy` connection's catalog not in `trinoCatalogs` |
  | `duplicate-connections` | warning | ≥ 2 `viaProxy` connections share a catalog; message lists each `#id name` and says columns come from the lowest ID |
  | `connection-bypasses-proxy` | warning | a connection with `viaProxy` false: "queries run as its own Trino user, not the signed-in person; its tables aren't listed" |
  | `connection-without-catalog` | warning | a connection with an empty catalog |
  | `rule-unknown-catalog` | warning | a rule key's catalog not in `trinoCatalogs` |
  | `rule-unknown-group` | warning | a rule lists a group not in `fileGroups` (exact match): "no active Metabase user is in X, or it doesn't exist; this grants nothing" |
  | `rule-narrows` | warning | a schema- or table-level key omits a group that `rules[parentKeys[key]]` lists |
  | `rule-column-without-table` | warning | a column-level key lists a group that `rules[parentKeys[key]]` doesn't |
  | `rule-not-in-metabase` | note | a schema/table/column key under a catalog with a `viaProxy` connection names something the schema file lacks |
  | `catalog-without-rules` | note | a catalog in `trinoCatalogs` with no rule key: Administrators only |

  Rule level: 1 part catalog, 2 schema, 3 table, 4 or more column.
- Response of `GET /api/admin/rules` (path unchanged):

```json
{"now": "...", "rules": {}, "rulesFormat": "standard", "groups": ["Analysts", "Teachers"],
 "sync": {"intervalSeconds": 30, "files": {}},
 "warnings": [],
 "catalogs": [{"name": "example_jdbc", "inTrino": true,
   "connections": [{"id": 1, "name": "trino", "lastScan": "..."}],
   "rules": [{"key": "example_jdbc", "level": "catalog", "groups": ["Analysts"]}],
   "tables": []}]}
```

  `catalogs` is the union described in Design, sorted; `inTrino` is null when `trinoCatalogs` is nil;
  `tables` are Task 7's, grouped by catalog; `rulesFormat` is `"custom"` when the rules don't decode as
  `map[string][]string`; `sync` is null without a status file. `parentKeys` comes from the same
  `decidingKeys` call as Task 7's `decided` (the rule keys' parent paths are in it).

- [ ] **Step 1: Write failing tests** in `warnings_test.go`, one per kind, each building a minimal
  `warningInput` and asserting exactly that warning (kind, severity, catalog, key). Include:
  - `TestRuleUnknownGroupCase`: rule lists `analysts`, file has `Analysts` → `rule-unknown-group`.
  - `TestRuleLevelDeepKey`: key `c.s.t.a.b` is column level, no panic.
  - `TestColumnNarrowingIsNotWarned`: `c.s.t: [A, B]`, `c.s.t.col: [A]` → no warning.
  - `TestNoCatalogChecksWhenUnknown`: `trinoCatalogs` nil → no `catalog-*`/`rule-unknown-catalog` warnings.
  - `TestCompose`: compose's real rules (`opa/rules.rego` values copied in), catalogs `example_jdbc,openapi`,
    one `viaProxy` connection to `example_jdbc` → exactly one warning, `catalog-not-in-metabase` for `openapi`.
- [ ] **Step 2: Rewrite `TestAdminRules`** to the new document (one golden JSON, like today), plus
  `TestAdminRulesCustomRulesFormat` (fake OPA returns `{"result": {"rules": "elsewhere"}}` → `rulesFormat`
  custom, a `rules-custom` warning, cells still filled).
- [ ] **Step 3: Run** `cd web && go test ./...` — expect FAIL.
- [ ] **Step 4: Implement.**
- [ ] **Step 5: Run** `just test-go` — expect PASS.
- [ ] **Step 6: Commit** "Warn about rules, connections and syncs that need attention on the admin page".

---

### Task 9: Admin page and integration test

**Files:**
- Modify: `web/frontend/src/AdminApp.vue`
- Create: `web/frontend/src/SyncStatus.vue`, `web/frontend/src/WarningList.vue`,
  `web/frontend/src/CatalogSection.vue`, `web/frontend/src/AccessCell.vue`
- Modify: `postman/collections/Integration Tests/Web/Rules as Admin.request.yaml`

**Interfaces:**
- Consumes: Task 8's response document.
- Components: `AccessCell` (prop `cell`: ✓ for read, `NULL` for masked, – for denied, ⚠ for error with the
  message in `title`; each with an `aria-label`), `WarningList` (prop `warnings`), `SyncStatus` (props
  `sync`, `now`, `connections`: "Groups synced 12 s ago · Column list synced 40 s ago · Metabase scanned
  example_jdbc 35 min ago", times relative to the response's `now`, plus "Trino's coordinator syncs its own
  copy of the groups with the same settings."), `CatalogSection` (prop `catalog`, `groups`, its warnings:
  heading, its connections listed together, its warnings, its rules list with "also covers tables added
  later" on catalog and schema rules, then the grid with a "Decided by" column showing `decidedBy` or "no
  rule: Administrators only").
- `AdminApp`: top-level warnings (no `catalog`) in a banner above everything, red for `warning`, muted for
  `note`; `rulesFormat == "custom"` hides rule lists and the "Decided by" column. Delete `ruleOnlyCatalogs`.

- [ ] **Step 1: Update the Postman test** to assert: `rulesFormat` is `standard`; `catalogs` names include
  `example_jdbc` and `openapi`; students table Teachers `read`, `email` Teachers `masked` with `decidedBy`
  `example_jdbc.public.students.email`; a `catalog-not-in-metabase` warning for `openapi`; `sync.files.group.lastSuccess` set.
- [ ] **Step 2: Run** `docker compose up --build -d` (images with Tasks 1–8), then `just test` — expect PASS.
- [ ] **Step 3: Build the page.** `cd web/frontend && npm run build` succeeds.
- [ ] **Step 4: Check it in a browser.** `DEV_EMAIL=admin@example.com npm run dev`, open the admin page:
  banner shows the `openapi` warning; `example_jdbc` lists its rules and connection; Teachers' `email` shows
  NULL with "Decided by example_jdbc.public.students.email"; stopping `web-opa` and reloading shows ⚠ cells
  and the failure banner, not a blank page.
- [ ] **Step 5: Commit** "Show rules, warnings, sync times and per-cell explanations on the admin page".

---

### Task 10: Docs

**Files:**
- Modify: `docs/identity-and-access.md` (schema file format, status file, `deciding_keys`, what the page's
  states and warnings mean, the coordinator caveat), `docs/deployment.md` (`web.metabaseLinkUrl`,
  `metabase.reverseProxyPort`, `TRINO_CATALOGS` is automatic), `README.md` (Metabase's Trino connection must
  use the reverse proxy's address, or the admin page warns)

- [ ] **Step 1: Write the docs.**
- [ ] **Step 2: Verify** `git grep -n 'metabaseUrl\b\|ruleOnlyCatalogs\|readers' docs README.md web helm` shows
  nothing stale.
- [ ] **Step 3: Commit** "Document the admin page's warnings and the files behind them".
