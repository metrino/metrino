# Deployment docs: Overview, Setting up Metabase, Web Panel

## Why

Everything after `helm install` is missing from the docs. Nothing says how to make the first Metabase admin account,
connect Metabase to Trino, turn on Google sign-in, or add people. The deployment page only says "once you … have
finished its setup". Some of this is in metrino's README, but only there, and in the README's terser, more
technical style. The deployment page is also long, and the web panel's setup sits in the middle of the default
install even though the web panel is optional.

The goal: someone who has never used Kubernetes or Metabase can go from nothing to a working Metrino, with people
signed in and seeing the right data, by reading the Deployment pages in order.

## Decisions (the user's)

1. **Three pages under Deployment, in this order:** Overview (the default deployment), Setting up Metabase, and the
   web panel. Helm Chart Options stays last.
2. **Setting up Metabase** covers the first admin account, Google sign-in, adding people, and connecting Trino.
3. **The web panel moves to its own page.** It says how to turn it on (`web.enabled` and friends), linking to
   Helm Chart Options' Web section. Its Google OAuth client comes from the same place in Google Cloud as the one
   for Metabase's Google sign-in.
4. **Link the relevant external docs:** Google Cloud, Metabase, oauth2-proxy and Trino.
5. **Written fresh, in the user's voice.** Don't copy the README's text; use it only as a source of facts. The
   voice is the user's own pages (`getting-started.md`, the opening of `deployment.md`): second person, "you will
   need", "Then, you can run:", links inline on names, short plain paragraphs, and a one-line reason where a step
   would otherwise seem arbitrary.
6. **`administration.md` is for day-to-day admin work** (managing permissions, creating accounts, monitoring the
   access rules). It's the user's page; this change doesn't write it.

## Design

### Overview (`docs/deployment.md`, sidebar "Overview")

Keeps what it has: Prerequisites, Getting a Kubeconfig, the deploy template (its six steps and "Let GitHub log in
to your cluster"), Manual installation (namespace, Trino's Secrets, installing the chart), and After Installing
(Upgrading, Renewing Trino's certificate). Changes:

- **Moved out:** "Create the web frontend's Secret" (to Web Panel), and "Create the Metabase API key" and
  "Rotating the Metabase API key" (to Setting up Metabase).
- The template's step 3 says the web Secret is only for the web panel, and links to that page instead of
  explaining it.
- The template's step 6, and the end of Manual installation, end with "next, set up Metabase", linking to it.
- Renewing Trino's certificate mentions `just renew-tls` for template users (my call: it's one line, and was a
  deferred minor from the template work).

### Setting up Metabase (`docs/metabase-setup.md`, new)

In the order someone does it:

1. **Create the first admin account.** Open the Metabase address; Metabase's setup page makes the first
   account, which is an admin. Do it straight away, since anyone who reaches the address before you can claim it.
   Use your work email, the one you'd sign in to Google with. Skip adding data there.
2. **Connect Metabase to Trino.** Add a database (Starburst) pointed at the reverse proxy: Host `127.0.0.1`, Port
   `9090` (or `metabase.reverseProxyPort`), Username `trino`, SSL off, "Optimized prepared statements" on, and the
   catalog. Say why, in plain words: the proxy tells Trino who's asking, so each person only sees their data; a
   connection straight to Trino gets denied. One Metabase database per Trino catalog; the sample connectors as the
   example.
3. **Create the Metabase API key** (Administrators group) and store it: `just rotate-api-key` with the template,
   or the `kubectl` command. Until then, queries fail and nobody is in a group. Rotating it is the same.
4. **Turn on Google sign-in (optional but recommended).** Create a "Web application" OAuth client in Google Cloud
   with the Metabase address as an Authorized JavaScript origin; paste only the client ID into Admin > Settings >
   Authentication > Sign in with Google. The Domain field (one domain in the free edition) lets anyone at your
   organization's domain make their own account on first sign-in.
5. **Add people and groups.** Create the groups your access rules name, spelled exactly the same. Add each person
   with the email they sign in with (or let the Domain setting add them), and put them in a group. New accounts
   land only in All Users, which Metrino doesn't pass to Trino, so they see no data until they're in a group.
   Deactivating someone in Metabase stops their queries right away.
6. **Check it works:** sign in as a person in a group, run a question, and read the group sync's log line.

### Web Panel (`docs/web-panel.md`, new; sidebar "Web Panel")

1. What it is: docs for everyone, admin pages and Prometheus for Administrators, behind Google sign-in. Only people
   who are in a Metabase group can get in, whatever `emailDomains` says.
2. Turning it on: a `values.yaml` snippet with `web.enabled`, `web.host` and `web.metabaseLinkUrl`, plus
   `emailDomains`, linking to Helm Chart Options' Web section. The web address needs DNS like Metabase's.
3. The OAuth client: if you made one for Metabase's Google sign-in, open the same client in Google Cloud, add
   `https://<web-host>/oauth2/callback` as an Authorized redirect URI, and get its client secret. If you didn't,
   make one the same way as on the Metabase page, with the redirect URI. (My call: one client for both, since
   Metabase never uses the secret and it's less to set up.)
4. Create the Secret (`just create-web-secret <client-id>`, or the `kubectl` command), then deploy.

### Elsewhere

- **Sidebar** (`docs/.vitepress/config.mts`): Overview, Setting up Metabase, Web Panel, Helm Chart Options. Only
  those lines change; the file has the user's uncommitted edits.
- **The template repo** (`metrino-deploy`, not yet published): its links to `#create-the-metabase-api-key`
  (README, AGENTS.md) and `#create-the-web-frontend-s-secret` (`values.yaml`) point at the new pages. AGENTS.md's
  step 9 also says to finish Metabase's setup first, linking to Setting up Metabase.

## Non-goals

- Writing `administration.md` (the user's page), `security.md` or `opa.md`.
- Changing metrino's README. (My call: it serves people working on Metrino itself with compose; it can link to the
  new pages later.)
- Changing the chart, or configuring Google sign-in through Metabase environment variables.

## Anti-goals

- Text that reads like the README: terse, technical, or assuming the reader knows Kubernetes or Metabase.
- District, mentor or school wording; use "your organization" and `example.org`.

## Left to the builder

- The exact external links, checked to return 200 when written: Metabase (setup, Starburst connection, API keys,
  Google sign-in, people and groups), Google Cloud (creating an OAuth client), oauth2-proxy (Google provider,
  cookie secret), Trino (its JDBC driver, for what "Optimized prepared statements" changes).
- What Google Cloud currently lets you do with an existing client's secret (shown once at creation, or can a new
  one be added), so step 3 of Web Panel is right.
- Wording, under decision 5. The user sees every page's wording before anything is committed.

## Done when

The docs site builds; every external link returns 200; every anchor the template links to exists; and the user has
approved the wording.
