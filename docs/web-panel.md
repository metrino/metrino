---
outline: [2, 3]
---

# Web Panel

Metrino comes with an optional web panel, a small website that runs next to Metabase. It has:

- Metrino's documentation for everyone who uses Metabase.
- Admin pages for your Metabase **Administrators**, which show what each group can read and warn about connections that skip Metrino's access rules.
- [Prometheus](https://prometheus.io/), which shows how Metabase and Trino are performing, if you turn it on with `prometheus.enabled`.

People sign in to the web panel with their Google accounts, through [OAuth2 Proxy](https://oauth2-proxy.github.io/oauth2-proxy/). Only people who are in at least one Metabase group (other than All Users) can get in, and only Administrators can see the admin pages. You can turn it on at any time, even during your first install, but nobody will be able to sign in until you've [set up Metabase](./metabase-setup.md), including its API key and your groups.

## Turn it on

The web panel is off by default. To turn it on, add a `web` section to your values file (in the deploy template, it's already in `values.yaml`, so you just need to fill it in):

```yaml
web:
  enabled: true
  host: metrino.example.org
  metabaseLinkUrl: https://metabase.example.org
  emailDomains: ["example.org"]
```

- `host` is the web address the panel will have. It needs its own DNS record pointing at your cluster, and HTTPS, the same way your Metabase address does. If your Metabase `ingress` needed `annotations` to get there, put the same ones under `web.ingressAnnotations`.
- `metabaseLinkUrl` is your Metabase address, so the panel can link to it.
- `emailDomains` only lets Google accounts at these domains sign in, like your organization's. If you leave it as `["*"]`, any Google account can try to sign in, but people still won't see anything unless they're in a Metabase group.

The [Helm Chart Options](./helm.md#web) page lists the rest of the web panel's settings.

## Get a Google OAuth client

The web panel needs a Google OAuth client, which is how Google knows which app people are signing in to. Unlike Metabase, it needs both the client ID and the client secret.

**If you already made a client for [Metabase's Google sign-in](./metabase-setup.md#turn-on-google-sign-in),** you can use the same one. Open the [Clients page](https://console.cloud.google.com/auth/clients) in the Google Cloud console, click your client, and add this under **Authorized redirect URIs**, where `<web-host>` is the `host` you set above:

```
https://<web-host>/oauth2/callback
```

Then click **Save**. If you saved the client secret when you made the client, you can use that. If you didn't, Google won't show it again, but you can click **Add Secret** on the same page to make a new one. A client can have two secrets at once, so this doesn't break anything that uses the old one.

**If you don't have a client yet,** create one by following [Google's guide](https://support.google.com/cloud/answer/15549257). If Google asks you to register your app first, the [Metabase page](./metabase-setup.md#turn-on-google-sign-in) explains the audience setting. Choose **Web application** as the application type, add the redirect URI above under **Authorized redirect URIs**, and copy the client secret right away, since Google only shows it once. If you'd like to use Google sign-in for Metabase later, you can add your Metabase address to this same client's **Authorized JavaScript origins**.

[OAuth2 Proxy's Google guide](https://oauth2-proxy.github.io/oauth2-proxy/configuration/providers/google#usage) explains these steps from OAuth2 Proxy's side, if you'd like more detail.

## Create the web panel's Secret

In the commands below, replace anything in angle brackets, like `<namespace>`, with your own value. If you used the deploy template, `<namespace>` and `<app-name>` are the `namespace` and `app` at the top of your `justfile`.

The web panel reads the client ID and secret from a Kubernetes Secret called `web-oauth2-proxy`, along with a cookie secret, which is just a random value OAuth2 Proxy uses to protect people's sign-ins. The web panel won't start until this Secret exists.

If you used the deploy template, run this from your repo with your client ID. It asks for the client secret without showing it, and makes the cookie secret for you:

```bash
just create-web-secret <client-id>
```

Otherwise, you can run these commands, pasting the client secret after the first one (it won't show what you paste). They also generate the cookie secret for you ([OAuth2 Proxy's docs](https://oauth2-proxy.github.io/oauth2-proxy/configuration/overview#generating-a-cookie-secret) explain how), and keep both secrets out of your shell history:

```bash
read -rs CLIENT_SECRET
(umask 077; openssl rand -base64 32 | tr -d '\n' | tr -- '+/' '-_' > cookie-secret)
printf '%s' "$CLIENT_SECRET" | kubectl create secret generic web-oauth2-proxy -n <namespace> \
  --from-literal=client-id=<client-id> --from-file=client-secret=/dev/stdin \
  --from-file=cookie-secret=cookie-secret
rm cookie-secret; unset CLIENT_SECRET
```

Then deploy your change. With the deploy template, commit and push your `values.yaml` and run the **Deploy** workflow. Otherwise, run the same `helm upgrade` command as in [Upgrading](./deployment.md#upgrading). Once the web panel's pod is running, open your web panel address and sign in with Google.

### Replacing the Secret

If you mistyped the client secret, or made a new one in Google Cloud, delete the Secret, create it again the same way, and restart the web panel so it reads the new one. You can do the restart from your cloud provider's console or another tool from [Looking inside your cluster](./cluster-tools.md#looking-inside-your-cluster), or with `kubectl`:

```bash
kubectl delete secret web-oauth2-proxy -n <namespace>
# create web-oauth2-proxy again here, with just or the commands above
kubectl rollout restart deployment/web -n <namespace>
```
