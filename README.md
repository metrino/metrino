# Metrino

Metrino (Metabase + Trino) puts Metabase dashboards on top of Trino, with per-user access rules enforced in Trino by OPA.

## Deployment
Trino has no ingress unless `trino.directAccess.enabled` is on (see Direct access to Trino below). Otherwise only the Metabase pod can reach it, inside the cluster, because Trino believes whatever user name a client sends.

The chart's settings, and how to add catalogs and plugins or write a values file for your cluster, are in [.agents/specs/2026-10-29-deployment-design.md](.agents/specs/2026-10-29-deployment-design.md).

These sections assume you can access your cluster via `kubectl`. Set up a [kubeconfig](https://kubernetes.io/docs/concepts/configuration/organize-cluster-access-kubeconfig/) if you have not already.

### Installing
Write a values file for your cluster (see [.agents/specs/2026-10-29-deployment-design.md](.agents/specs/2026-10-29-deployment-design.md)) and a rules file for who can read what (see `opa/rules.rego` for the format), then:

```
helm dependency build ./helm
helm upgrade --install metrino ./helm -n metrino --create-namespace \
  -f <your-values.yaml> \
  --set-file accessPolicy.rules=<your-rules.rego> \
  --set trino.identityImage.tag=<tag>
```

Also set `sampleConnectors.image.tag` if you turn those on. `web.image.tag` defaults to the chart's appVersion.

### Metabase API key
The reverse proxy (a sidecar in the Metabase pod) uses a Metabase API key to look up which user ran each query, and the Metabase sync (a sidecar in the Trino coordinator pod) uses it to read users and groups. The web panel's pod (when `web.enabled` is true) runs its own Metabase sync with it too. Each reads the key from a file mounted from the `metabase-api-key` Secret. The Secret is optional, so the pods start without it, but until it exists queries through the proxy fail and the Metabase syncs keep the empty group file they write at startup, so nobody is in any group.

Once Metabase is up, create the key under Admin > Settings > Authentication > API keys, in the Administrators group, then create the Secret:

```
kubectl create secret generic metabase-api-key -n metrino \
  --from-literal=api-key=<metabase-api-key>
```

The proxy and the Metabase syncs read the file on every request, and Kubernetes updates it within about a minute of the Secret being created or changed, so nothing needs a restart. To rotate the key, replace the Secret:

```
kubectl create secret generic metabase-api-key -n metrino \
  --from-literal=api-key=<metabase-api-key> --dry-run=client -o yaml | kubectl apply -f -
```

### Trino's Secrets
Trino requires a password from every client, over HTTPS. It has two accounts: `metabase`, which the reverse proxy signs in as, and `prometheus`. Create their passwords, the secret Trino's nodes share, and Trino's self-signed certificate before the first deploy (needs `kubectl`, `just`, `openssl` and `htpasswd`, from apache2-utils):

```
just create-login-secrets metrino            # trino-password: the password file and both passwords
just create-shared-secret metrino            # trino-internal-secret
just create-tls-secret metrino metrino       # trino-tls, for namespace metrino and release metrino
```

The certificate is valid for 825 days. To renew it, delete the `trino-tls` Secret, rerun `just create-tls-secret`, and restart Trino, Metabase and Prometheus.

### Metabase's Trino connection
Metabase must reach Trino through the reverse proxy, so that each query runs in Trino as the Metabase user who ran it. Trino's access policy gives the connection's own user (`trino`) metadata only, so if the connection still points straight at Trino, every dashboard query is denied.

The connection is stored in Metabase's database, not in the Helm chart, so set it by hand once after the first deploy that includes the proxy. In Metabase, go to Admin > Databases > trino and change only:

- Host: `127.0.0.1`
- Port: `9090` (the chart's `metabase.reverseProxyPort`; use its value if you changed it)
- Optimized prepared statements: on

The last one matters for any query with a parameter, such as a dashboard filter or a `{{variable}}` in a SQL question. With it off, Trino's JDBC driver sends such a query as a `PREPARE` followed by a separate `EXECUTE`, and only the `PREPARE` carries the Metabase user, so the proxy refuses the `PREPARE` with an error telling you to turn this on. With it on, the query and its user go in one `EXECUTE IMMEDIATE` request.

Leave everything else as it is: Username `trino` (the user the policy expects for Metabase's metadata queries), the catalog, and SSL off. Use `127.0.0.1` rather than `localhost`: the proxy listens only on IPv4 loopback, and `localhost` can also resolve to `::1`.

To check it worked, open a dashboard and confirm its cards load. Then look for the proxy's lookups in its logs:

```
kubectl logs deploy/metabase-deployment -c trino-reverse-proxy -n metrino
```

Each query should log a line like `Metabase user 7 is alice@example.com`.

Every Trino connection in Metabase must use this address. The admin page (see Web panel) compares each connection's host and port with the proxy's, and for one that doesn't match it warns that the connection bypasses the proxy and leaves its tables out.

Each Metabase database reads one Trino catalog. To use the sample data sources (`sampleConnectors.enabled`), add a database for it under Admin > Databases > Add database: Starburst, Host `127.0.0.1`, Port `9090` (as above), Username `trino`, SSL off, Optimized prepared statements on, and Catalog `example_jdbc`. Add another with Catalog `openapi` for the HTTP source.

### Users and roles
Users and their roles live in Metabase (see `.agents/specs/2026-10-29-identity-and-access-design.md`). An admin adds each person under Admin > People, with the email they sign in with, and puts them in the group for their role. The Metabase sync copies every group except All Users to Trino every 30 seconds, under the group's Metabase name:

Administrators read everything. Every other group reads what the deployment's rules file allows. With compose's sample rules (`opa/rules.rego`):

| Metabase group | Data in compose |
|---|---|
| Administrators | everything |
| Analysts | all the sample data, and raw SQL in Metabase |
| Teachers | district tables, without student names, contact details or grades |

Once, create the **Analysts** and **Teachers** groups in Metabase under Admin > People > Groups (Administrators is built in). Group names must match the access rules exactly, case and spaces included. A group the rules don't name reads no data, so a misspelled or renamed group denies access rather than granting it.

To check the sync, read its log. Each change to the groups logs a line with the number of users per group:

```
kubectl logs deploy/metrino-trino-coordinator -c metabase-sync -n metrino
```

It should show `metabase-sync: wrote /groups/group.txt (Administrators: 1, Analysts: 1, Teachers: 1)`. Deactivating someone in Metabase stops their queries straight away (the proxy checks Metabase on every query) and removes them from the next file.

To change what a group can read, edit your deployment's rules file (`opa/rules.rego` for compose) and update its tests to match. The comment at the top of `rules.rego` explains the format, and `.agents/specs/2026-10-29-identity-and-access-design.md` has examples.

### Web panel
The docs and admin website (`web/`) shows docs to anyone in a Metabase group and the admin pages to Administrators. On a cluster people sign in with Google through oauth2-proxy, and the web server trusts the email it passes in `X-Forwarded-Email`. In compose there is no oauth2-proxy: the site is at `localhost:8000`, and you set the header yourself, e.g. `curl -H 'X-Forwarded-Email: admin@example.com' localhost:8000/admin/`. Compose publishes the port on `127.0.0.1` only, since anyone who could reach it could send any `X-Forwarded-Email`. The compose web OPA doesn't watch its files, so after changing `helm/opa/policy.rego` or `opa/rules.rego`, run `docker compose restart web-opa`. What the admin access page shows and warns about is in `.agents/specs/2026-10-29-identity-and-access-design.md`.

#### Deploying
The web pod needs two things before the first deploy that includes it. Without the Secret, the pod doesn't start.

1. Create a Google OAuth client in the same Cloud project as Metabase's, with the redirect URI `https://<web-host>/oauth2/callback`, where `<web-host>` is the chart's `web.host`.
2. Create the Secret oauth2-proxy reads, with the client's ID and secret:

```
kubectl create secret generic web-oauth2-proxy -n metrino \
  --from-literal=client-id=<id> --from-literal=client-secret=<secret> \
  --from-literal=cookie-secret="$(openssl rand -base64 32 | tr -- '+/' '-_')"
```

The pod's Metabase sync reads the `metabase-api-key` Secret too, and picks up a new key without a restart (see Metabase API key).

To check it worked, sign in at `https://<web-host>`, then read each container's log. The Metabase sync logs the same line as the coordinator's, and oauth2-proxy logs each sign-in:

```
kubectl logs deploy/web -c metabase-sync -n metrino
kubectl logs deploy/web -c oauth2-proxy -n metrino
kubectl logs deploy/web -c web -n metrino
kubectl logs deploy/web -c opa -n metrino
```

Then check that nobody can pass themselves off as an admin. The web server believes `X-Forwarded-Email`, and oauth2-proxy must replace any value the client sends. Sign in as someone in a Metabase group other than Administrators (Teachers, say) and copy the session cookies from the browser: every cookie whose name starts with `_oauth2_proxy` (a long session is split into `_oauth2_proxy_0`, `_oauth2_proxy_1` and so on), written as `name=value; name=value`. First send the cookies alone, to show it works and that the person has a group:

```
curl -s -o /dev/null -w '%{http_code}\n' --cookie '<cookies>' https://<web-host>/
```

It must answer 200. Anything else (302, 401, 403) means the cookies weren't accepted or the person has no group, so the next request proves nothing; sign in again and redo this one. Then forge the header with the email of a real Administrator (someone who would see `/admin/` if the forgery worked):

```
curl -s -o /dev/null -w '%{http_code}\n' -H 'X-Forwarded-Email: <administrator-email>' --cookie '<cookies>' https://<web-host>/admin/
```

It must answer 403. A 200 means the forged header got through; scale the web Deployment to zero until it's fixed:

```
kubectl scale deployment/web --replicas=0 -n metrino
```

### Direct access to Trino
Off by default. With `trino.directAccess.enabled`, people sign in to Trino's web UI, the Trino CLI (`--external-authentication`) or JDBC tools (`externalAuthentication=true`) with Google, at `trino.directAccess.host`. Trino's user is the Google email (`principal-field=email`), so the group file and the access rules apply as they do through Metabase. Any Google account can sign in, but one without a Metabase group reads no tables. Password sign-in stays on for Metabase and Prometheus, and is reachable through the ingress too. Only `metabase` may impersonate, so an `X-Trino-User` header from anyone else is refused. The page for people setting it up is `docs/direct-access.md`.

The chart then adds an Ingress to Trino's 8443 and a NetworkPolicy that opens 8443 to any source (`helm/templates/trino-direct-access.yaml`), and the OAuth2 settings, which are tpl'd entries in `trino.additionalConfigProperties` (the Trino chart doesn't tpl `server.config.authenticationType`, so an entry overrides it: Trino keeps a repeated property's last value). Workers get the same `additionalConfigProperties` and can't take these settings, so the chart fails to render with `trino.server.workers` above 0. The ingress controller must end TLS and connect to Trino over HTTPS without checking its self-signed certificate (for ingress-nginx, `nginx.ingress.kubernetes.io/backend-protocol: HTTPS` in `trino.directAccess.ingressAnnotations`).

Before the first deploy with it on:

1. Create a Google OAuth client (or reuse the web panel's) with the redirect URIs `https://<trino-host>/oauth2/callback` and `https://<trino-host>/ui/logout/logout.html`.
2. Create the Secret with the client's ID and secret. Trino doesn't start without it (`Environment variable is not set: CLIENT_ID`), and reads it only at startup, so restart the coordinator after replacing it:

```
just create-trino-oauth-secret metrino <client-id>    # trino-oauth2-secret; asks for the client secret
```

To check it worked, open `https://<trino-host>/ui/` and sign in, or run `trino --server https://<trino-host> --external-authentication` and `SELECT current_user;`, which should print your Google email.
