# Web Frontend Design

Agreed in conversation on 2026-10-31. A website, separate from Metabase, with documentation for everyone who
has a role and an admin section for Administrators. It reuses Metabase's users and groups, and has no
access to Trino.

## Who sees what

| Section | Who | Contents |
|---|---|---|
| Docs (`/`) | Anyone in at least one group in the group file (Administrators, Analysts, Teachers, ...) | Files from a static directory. Docs content and tooling are deferred. |
| Admin (`/admin/`, `/api/admin/...`) | Administrators only | For now, the access rules per group. Trino monitoring comes later. |

The group file is the one the group sync writes for Trino: one `group:email,email` line per Metabase group,
All Users left out. Someone in Metabase with no other group isn't in the file, so they see nothing. That's
intended: someone with no role reads no data either.

## The pod (Kubernetes)

One Deployment, `web`, one replica, four containers:

| Container | Image | Job |
|---|---|---|
| oauth2-proxy | `quay.io/oauth2-proxy/oauth2-proxy:v7.15.5` | Google sign-in. Listens on `0.0.0.0:4180`, the only port in the Service. Forwards to `http://127.0.0.1:8000` with `X-Forwarded-Email`. `--email-domain` from `web.emailDomains`, default `*`. |
| web | `ghcr.io/kemley76/school-data-agg-web` (new, `web/`) | Listens on `127.0.0.1:8000`, so only oauth2-proxy can reach it; that's why it can trust `X-Forwarded-Email`. Checks the group file on every request. |
| group-sync | the identity image, `group-sync` | A native sidecar (init container, `restartPolicy: Always`), configured like the coordinator's: `SYNC_INTERVAL=30s`, startup probe on the file. Writes `/groups/group.txt` into the pod's own `emptyDir`. |
| opa | `openpolicyagent/opa:1.21.2-static` | `127.0.0.1:8181`. Mounts the `trino-opa-policies` ConfigMap read-only, so it answers exactly as Trino's OPA does. Runs with `--authorization=basic` and a read-only `system.authz` policy. Requests 10m CPU and 32Mi, limit 128Mi. |

- One group sync per consumer. The group file can't be shared with the coordinator: VT Discovery's only
  StorageClass, `ceph-rbd`, is ReadWriteOnce.
- Trino's OPA stays loopback-only and unchanged. OPA's API accepts unauthenticated writes by default; in a
  test, one `PUT /v1/policies/...` replaced the policy.
- Nothing in the web pod can reach Trino, and the Trino pods don't change.
- The Metabase API key is only in the group sync's environment.

## The web server

Every request except `/healthz` goes through one check, which fails closed:

1. Exactly one `X-Forwarded-Email` value, not empty. Otherwise 403.
2. Read the group file, compare emails case-insensitively, and find the person's groups. A file that can't
   be read gives 503. No groups gives 403.
3. Route by path. The admin routes also need the group `Administrators`; otherwise 403.

| Path | Who | Response |
|---|---|---|
| `/healthz` | anyone (probes) | `200 ok`, no check |
| `/api/me` | any group | `{"email": "...", "groups": [...], "admin": true/false}` |
| `/api/admin/rules` | Administrators | `{"rules": {...}}`: the `rules` document from its OPA (`GET /v1/data/trino/rules`). 502 if OPA can't be reached. |
| `/admin/...` | Administrators | static files from `<static dir>/admin` |
| `/...` | any group | static files from `<static dir>` |

Directory listings are never served: a directory without `index.html` is 404.

Configuration (environment): `WEB_HOST` (default `127.0.0.1`), `WEB_PORT` (`8000`), `GROUP_FILE`
(required), `OPA_URL` (`http://127.0.0.1:8181`), `STATIC_DIR` (`/srv/www`).

## Local development and tests

No oauth2-proxy in compose: the tests trust it, and send `X-Forwarded-Email` themselves, which is exactly what
the web server sees in production. In compose the web server listens on `0.0.0.0:8000` (published as
`localhost:8000`). It reads the group file from the shared `trino-groups` volume, and has its own OPA
service, run as in Kubernetes. To browse it, set the header with a browser extension. The server has no
"default user" setting.

## Deployment

- Off by default in the chart (`web.enabled: false`), on in `deploy/discovery-values.yaml`.
- Host `capstone-data-agg-web.discovery.cs.vt.edu`. The ingress certificate is `*.discovery.cs.vt.edu`,
  which only covers names one level down.
- Google: the same Cloud project as Metabase's Google sign-in, a second OAuth client, redirect URI
  `https://capstone-data-agg-web.discovery.cs.vt.edu/oauth2/callback`.
- Manual steps: the OAuth client, and a Secret `web-oauth2-proxy` with `client-id`, `client-secret` and
  `cookie-secret`. The `metabase-api-key` Secret already exists; after rotating it, restart the web pod too.
- `web.emailDomains` stays `*` until production data arrives. The web server's group check applies regardless.

## Deferred

- Docs content and tooling, and the React admin app.
- Trino monitoring.
- Table and column names for the admin page, from Trino through a sidecar in the coordinator pod, or from
  Metabase's API.
- Restricting `web.emailDomains`, or an oauth2-proxy allow-list of people with a role.

## Rejected

- Trino file-based access control. Per-catalog files aren't supported by the PostgreSQL connector or the
  openapi plugin. System-level rules have first-match ordering and no unit tests. Their list-only access needs
  an `INSERT` privilege on a `read-only` catalog. And table procedures go unchecked.
- Syncing data rules from Metabase: open-source Metabase has no per-group column rules, and View data is
  fixed at "Can view".
- Exposing Trino's OPA to the web pod. It's on Trino's critical path, and it would need authorization, a new
  listen address, a Service and a NetworkPolicy rule, which fail silently if dropped.
- A shared group file on a PVC (see above), and the web server calling Metabase directly (the API key in an
  internet-facing container).
