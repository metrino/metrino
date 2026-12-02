# Admin Page: Dotted Names, Sync Times and Security Headers

**Goal:** Fix the second review of branch `feat/admin-dashboard`: names containing "." are handled
explicitly (in Trino's policy, not only on the page), the sync times survive restarts and tick live, each
synced file is read once per request, the web server sends security headers, and the small design issues are
gone.

**Out of scope (decided):** caching the admin page's OPA lookups (needs its own design), and frontend tests
(Vitest). The committed plan files stay: `docs/superpowers/plans/` already holds plans on `main`.

## Design

Decisions from the review discussion (2026-11-08):

- **Names containing "." are readable by Administrators only.** A rules key joins names with ".", so a rule
  `c.s.t.a` written for column `a` of table `t` also matched a table named `t.a` in schema `s`. Checked
  against OPA 1.21.2: a group on `c.s.t.a` could read the whole table `c.s."t.a"`. The policy now refuses to
  match any rules key for a path with a "." in any of its names. Such a schema or table is readable by
  Administrators only, and such a column comes back NULL for everyone else. A rules key therefore names at
  most `catalog.schema.table.column`: a key of five or more parts can't match anything. The admin page warns
  about each table with a dotted name or dotted columns, and about each key of more than four parts.
- **`deciding_keys` answers with an array** in the order of `input.paths`, with `null` where no key decides
  (including dotted paths). An object keyed by the joined path made OPA fail the whole request with
  `eval_conflict_error` when two paths joined to the same text. The web server keys its Go maps by the JSON
  encoding of the path, which can't collide.
- **A rule's parent** is the key's first parts without the last one, only for keys of two to four parts.
  With keys capped at four parts there is no column name with "." to mis-split.
- **Sync times come from the synced files themselves.** After each successful sync of a file, the Metabase
  sync sets the file's modification time to the run's start, even when its contents didn't change. The
  placeholder empty group file written at startup gets the Unix epoch as its modification time, meaning
  "never synced". The time therefore survives a restart of the sync. The status file keeps the interval and
  each file's last error only (no `lastSuccess`).
- **The web server reads each file once per request**, taking its contents and modification time from the
  same open file. The admin handler reads the group file once (it read it twice). The page always shows the
  group file's sync time, and the schema file's when `SCHEMA_FILE` is set. Sync warnings (failing, stale,
  never succeeded) appear only when the status file exists; without it there are none, and the
  `sync-status-unknown` note goes away.
- **Live timer.** The page measures from the server's clock (as before, so a wrong browser clock can't make a
  sync look stale): it takes the offset between the server's `now` and the browser's clock at load, then
  ticks every second. The Catalogs tab's "scanned … ago" uses the same clock.
- **Security headers** on every response from the web server: `Content-Security-Policy` (`default-src
  'self'`, `img-src 'self' data:`, `object-src 'none'`, `base-uri 'none'`, `form-action 'self'`,
  `frame-ancestors 'none'`), `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy:
  same-origin`, `Cross-Origin-Opener-Policy: same-origin`; JSON answers also get `Cache-Control: no-store`.
  No HSTS: TLS ends at the ingress, which sets it.
- **Design clean-ups:** one helper for "is this catalog one of Trino's"; gofmt
  `trino/identity/metabase/metabase.go`; CI and `just test-go` fail on unformatted Go.

## Tasks

### 1. Policy: dotted names and `deciding_keys` (`helm/opa/policy.rego`)
- [x] `plain(path)`: no name in path contains ".". `most_specific_key(path)` requires it.
- [x] `deciding_keys := [deciding_key(path) | some path in input.paths]`, `default deciding_key(_) := null`.
- [x] Tests (`helm/opa/tests/`): a group on `c.s.t.a` can't read table `c.s."t.a"` and can still read column
      `a` of `c.s.t`; a dotted column of a readable table is masked; a dotted schema is denied; admins read all
      of them; `deciding_keys` keeps input order, gives null for uncovered and dotted paths, and answers the
      colliding pair from the review without a conflict.
- [x] Comment in `opa/rules.rego` and `deploy/opa/rules.rego` on dotted names.

### 2. Web server: dotted names (`web/access.go`, `web/server.go`, `web/warnings.go`)
- [x] `decidingKeys` decodes the array, checks its length, returns a map keyed by `pathID(path)` (JSON).
- [x] `parentPath(key)` for keys of 2–4 parts; used for both asking and `parentKeys`.
- [x] `ruleLevel`: 4 parts is "column", more is "unusable".
- [x] Warnings: `rule-too-many-parts` (warning, per key of 5+ parts; no other rule checks for it);
      `name-with-dot` (warning, per table whose schema or table name has a "." or that has dotted columns).
      `missingFromSchema` handles 2–4 parts only.
- [x] Tests.

### 3. Metabase sync: times in the files (`trino/identity/cmd/metabase-sync`)
- [x] `runOnce` sets a file's modification time to `now` after its successful sync; a failure to do so is the
      run's error.
- [x] `createEmptyFile` sets the epoch as the modification time.
- [x] `fileStatus` loses `LastSuccess`.
- [x] Tests.

### 4. Web server: read once, times from files (`web/inputs.go`, `web/groups.go`, `web/server.go`, `web/warnings.go`)
- [x] `readFile(path)`: contents and modification time from one open file. `readGroupFile` returns the time
      too; `groupNames(lines)` and `pageGroups(names, rules)` take what was read.
- [x] `sync` in the document: `{"intervalSeconds": n or 0, "files": {"group": {"syncedAt", "lastError",
      "lastErrorAt"}, "schema": {...}}}`; `syncedAt` null for a missing file or the epoch placeholder.
- [x] Warnings use `syncedAt` and the status file, only when the status file exists. Remove
      `sync-status-unknown`.
- [x] Tests; Postman's "Rules as Admin" checks `syncedAt`.

### 5. Frontend: live timer (`web/frontend/src`)
- [x] `useServerClock(now)`: a ref of the server's time in milliseconds, ticking each second.
- [x] `ago(time, nowMs)`; `SyncStatus` and `CatalogCard` use the clock; `SyncStatus` reads `syncedAt`.

### 6. Security headers (`web/server.go`)
- [x] Middleware around `canonical`; `Cache-Control: no-store` in `writeJSON`.
- [x] Check the built pages have no inline script or style that the policy would block.
- [x] Tests.

### 7. Clean-ups
- [x] `catalogInTrino(trinoCatalogs, name)` used by `catalogEntries` and the warnings.
- [x] gofmt; a gofmt check in CI's Go step and `just test-go`.

### 8. Docs and verification
- [x] `docs/identity-and-access.md`: dotted names, `deciding_keys`'s array, the status file, sync times,
      warnings table, headers. Comments in `metabase-sync/main.go`, `web/main.go`.
- [x] `go vet`, `go test -race` in both modules, gofmt, OPA tests with both rules files, `npm run build`,
      `just test-helm`.
