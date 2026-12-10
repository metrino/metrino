---
outline: [2, 3]
---

# Direct Access to Trino

Most people get to their data through Metabase, but some, like analysts who'd rather write SQL in their own tools, may want to query Trino directly. Metrino can let them, with an optional setting called direct access. When it's on, Trino gets its own web address, and people can sign in to [Trino's web UI](https://trino.io/docs/current/admin/web-interface.html), the [Trino CLI](https://trino.io/docs/current/client/cli.html) or other SQL tools with their Google accounts.

Direct access follows the same access rules as Metabase. Trino knows each person by their Google email, so as long as it's the same email as their Metabase account, they're in the same groups and can read the same tables and columns. Nobody can change data this way either.

Direct access is off by default. Before you turn it on, there are a few things to know:

- **Any Google account can sign in.** People who aren't in a Metabase group can't read any of your tables, but they can still run queries that don't read your data, like `SELECT 1`.
- **Trino's own accounts can sign in from outside your cluster too.** Metabase and Prometheus sign in to Trino with passwords, and those work at Trino's new address as well. They're long and random, so nobody will guess them, but anyone who can read the `trino-password` Secret could use them from anywhere, so keep that list of people short.
- **It only works with a single Trino server,** which is the default (`trino.server.workers` set to `0`).

The [Security Overview](./security.md) explains how the rest of Metrino's access control works.

## Turn it on

To turn it on, add a `directAccess` section under `trino` in your values file (in the deploy template, that's the `trino` section of `values.yaml`):

```yaml
trino:
  directAccess:
    enabled: true
    host: trino.example.org
    ingressAnnotations:
      nginx.ingress.kubernetes.io/backend-protocol: HTTPS
```

- `host` is the web address Trino will have. Like your Metabase address, it needs its own DNS record pointing at your cluster, and HTTPS. If your Metabase `ingress` needed `annotations` to get there, put the same ones under `ingressAnnotations` too.
- `ingressAnnotations` also needs to tell your ingress controller (the part of your cluster that brings outside traffic to your apps) to connect to Trino over HTTPS, since Trino only accepts sign-ins that way. Trino's certificate is one Metrino made for itself, so the controller can't check it, and shouldn't try. The annotation above does both for [ingress-nginx](https://kubernetes.github.io/ingress-nginx/user-guide/nginx-configuration/annotations/#backend-protocol). If your cluster uses a different ingress controller, ask whoever manages your cluster which setting does the same.

Don't deploy this yet, though. With direct access on, Trino won't start until you've created its Secret, which needs a Google OAuth client.

## Get a Google OAuth client

Trino needs a Google OAuth client, which is how Google knows which app people are signing in to. It needs these two redirect URIs, where `<trino-host>` is the `host` you set above:

```
https://<trino-host>/oauth2/callback
https://<trino-host>/ui/logout/logout.html
```

If you already have a client for the [web panel](./web-panel.md) or [Metabase's Google sign-in](./metabase-setup.md#turn-on-google-sign-in), you can use the same one. Otherwise, create one. Either way, [Get a Google OAuth client](./web-panel.md#get-a-google-oauth-client) on the web panel's page walks you through it; just add the two redirect URIs above instead of the web panel's. You'll need the client ID and the client secret.

## Create Trino's OAuth Secret

In the commands below, replace anything in angle brackets, like `<namespace>`, with your own value. If you used the deploy template, `<namespace>` and `<app-name>` are the `namespace` and `app` at the top of your `justfile`.

Trino reads the client ID and secret from a Kubernetes Secret called `trino-oauth2-secret`. If you have our justfile from the [manual installation](./deployment.md#create-trino-s-secrets), you can run this with your client ID. It asks for the client secret without showing it:

```bash
just create-trino-oauth-secret <namespace> <client-id>
```

Otherwise, you can run these commands, pasting the client secret after the first one (it won't show what you paste). They keep the secret out of your shell history:

```bash
read -rs CLIENT_SECRET
printf '%s' "$CLIENT_SECRET" | kubectl create secret generic trino-oauth2-secret -n <namespace> \
  --from-literal=CLIENT_ID=<client-id> --from-file=CLIENT_SECRET=/dev/stdin
unset CLIENT_SECRET
```

Then deploy your change. With the deploy template, commit and push your `values.yaml` and run the **Deploy** workflow. Otherwise, run the same `helm upgrade` command as in [Upgrading](./deployment.md#upgrading). Once Trino's pod is running, point your Trino address at the address from `kubectl get ingress -n <namespace>`, the same way you did for Metabase, and you're ready to [connect](#connect-to-trino).

### Replacing the Secret

If you mistyped the client secret, or made a new one in Google Cloud, delete the Secret, create it again the same way, and restart Trino so it reads the new one:

```bash
kubectl delete secret trino-oauth2-secret -n <namespace>
# create trino-oauth2-secret again here, with just or the commands above
kubectl rollout restart deployment/<app-name>-trino-coordinator -n <namespace>
```

## Connect to Trino

However you connect, Trino sends you to Google to sign in, and then runs your queries as your Google email.

### In your browser

Open `https://<trino-host>/ui/`. Trino's web UI shows your queries and how they're doing, which is handy for checking on a slow one. It's for watching queries, not writing them, so use the CLI or another SQL tool for that.

### With the Trino CLI

[Download the Trino CLI](https://trino.io/docs/current/client/cli.html#installation) (it needs Java), and then run:

```bash
trino --server https://<trino-host> --external-authentication
```

The CLI opens a browser window for you to sign in with Google, or prints a link if it can't. Once you've signed in, you can run queries, like `SHOW CATALOGS;` to see which data sources Trino has.

### From other SQL tools

Many SQL tools, like [DBeaver](https://dbeaver.io/), connect to Trino with its [JDBC driver](https://trino.io/docs/current/client/jdbc.html). Use this connection URL, and the tool will open a browser window for you to sign in with Google:

```
jdbc:trino://<trino-host>:443?SSL=true&externalAuthentication=true
```

## Turn it off

To turn direct access off, set `enabled` back to `false` under `trino.directAccess` and deploy again. Trino's web address goes away, and people go back to reaching their data through Metabase. You can then delete the Secret too:

```bash
kubectl delete secret trino-oauth2-secret -n <namespace>
```
