# Deployment docs pages Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Split the deployment docs into Overview, Setting up Metabase and Web Panel, so a newcomer can go from
nothing to a working Metrino by reading them in order.

**Architecture:** Two new VitePress pages and an edited `deployment.md` in metrino's `docs/`, a sidebar change, and
link updates in the template repo. The "test" for docs is a check script (build, anchors, external links,
forbidden wording, no copied README lines) written first and run after each task.

**Tech Stack:** VitePress (`npm run docs:build`), Markdown, bash, curl.

**Spec:** `.agents/specs/2026-12-05-deployment-docs-pages-design.md`

## Global Constraints

- Written fresh in the user's voice (`docs/getting-started.md`, the opening of `docs/deployment.md`): second
  person, "you will need", "Then, you can run:", links inline on names, short plain paragraphs. The README is a
  fact source only; no sentence copied or lightly reworded from it.
- Audience: data analysts new to Kubernetes, Helm and Metabase admin. Define a term the first time it appears.
- No school-district, mentor or VT wording. Use "your organization" and `example.org`.
- Every external link returns 200 when written.
- `docs/.vitepress/config.mts` and `docs/helm.md` have the user's uncommitted edits: change only the sidebar's
  Deployment items in `config.mts`, and don't touch `helm.md`.
- Nothing is committed until the user approves the wording of all three pages (Task 5).

## Review Focus

1. Someone who skipped Google sign-in in Metabase reaches the Web Panel page: it must tell them how to make a
   client from scratch, not assume one exists. (Task 3 check: the page has both paths.)
2. Someone who created the Metabase OAuth client and didn't save its secret: the Web Panel page must say how to get
   one now, per Google's current behavior. (Task 3, verified against Google's docs.)
3. A template user following the Overview: every link from the template's six steps lands on a heading that
   exists. (Task 1 check: anchor list.)
4. Someone who adds people before making groups, or misspells a group: the Metabase page says names must match the
   rules exactly and that a person in no group sees nothing. (Task 2 grep.)
5. The Metabase address isn't reachable yet (DNS not set): the first-admin step says to wait until the address
   opens, and that whoever finishes setup first becomes admin. (Task 2 grep.)

---

### Task 1: The check script

**Files:**
- Create: `<workspace>/docs-check.sh` (in this plan's `.superpowers/sdd/` workspace; not committed)

**Interfaces:**
- Produces: `docs-check.sh` exit 0 when all pass; prints one `FAIL: ...` line per failure.

- [ ] **Step 1: Write `docs-check.sh`.** Run from metrino's root. Checks, each printing `FAIL: <what>`:
  - `npm run docs:build` succeeds.
  - These anchors exist in the built HTML (`docs/.vitepress/dist`): `deployment.html#getting-a-kubeconfig`,
    `#let-github-log-in-to-your-cluster`, `#using-the-deploy-template-recommended`;
    `metabase-setup.html#create-the-first-admin-account`, `#connect-metabase-to-trino`,
    `#create-the-metabase-api-key`, `#turn-on-google-sign-in`, `#add-people-and-groups`;
    `web-panel.html#turn-it-on`, `#get-a-google-oauth-client`, `#create-the-web-panel-s-secret`.
  - No `create-the-web-frontend-s-secret` or `deployment.html#create-the-metabase-api-key` left in `docs/*.md`
    or in `../metrino-deploy` (excluding `.git`).
  - Every `https://` link in `docs/deployment.md`, `docs/metabase-setup.md`, `docs/web-panel.md` returns 200
    (`curl -sL -o /dev/null -w '%{http_code}'`, generic user agent; github.com/metrino/* may be skipped only if
    private).
  - `grep -niE 'district|school|mentor|vermont|\bvt\b'` finds nothing in the three pages.
  - No line of the three pages longer than 60 characters appears verbatim (after trimming) in `README.md`.
  - Each page in the sidebar: `config.mts` has links `/metabase-setup` and `/web-panel` under Deployment, in the
    order Overview, Setting up Metabase, Web Panel, Helm Chart Options.
- [ ] **Step 2: Run it.** Expected: FAIL lines for the missing pages, anchors and sidebar entries; build passes.

### Task 2: Setting up Metabase

**Files:** Create `docs/metabase-setup.md`; Modify `docs/.vitepress/config.mts` (Deployment items only).

**Interfaces:** Produces the `metabase-setup.html` anchors listed in Task 1.

- [ ] **Step 1: Verify facts and links first:** Metabase setup
  (https://www.metabase.com/docs/latest/getting-started/setting-up-metabase), Starburst connection, API keys,
  Google sign-in, people and groups pages; Google Cloud "create an OAuth client"; Trino JDBC driver docs. Note the
  Metabase setting name for "Optimized prepared statements" and what it maps to in Trino's JDBC driver.
- [ ] **Step 2: Write the page.** Title `# Setting up Metabase`. Headings, in order (exact text, they make the
  anchors): `## Create the first admin account`, `## Connect Metabase to Trino`, `## Create the Metabase API key`
  (with `### Rotating the API key`), `## Turn on Google sign-in`, `## Add people and groups`,
  `## Check that it works`. Content as the spec's "Setting up Metabase" section, including: setup is claimable by
  whoever finishes first; use your work Google email; the connection table (Starburst, `127.0.0.1`, `9090` or
  `metabase.reverseProxyPort`, Username `trino`, SSL off, Optimized prepared statements on, catalog) with the
  plain reason; `just rotate-api-key` or the `kubectl` command reading the key from stdin, not as an argument;
  JavaScript origin only, client ID only; the Domain field (one domain in the free edition); group names match
  the rules exactly; All Users isn't passed to Trino; deactivating stops queries; the group sync log command
  with `<app-name>` and `<namespace>`.
- [ ] **Step 3: Sidebar:** Deployment items become Overview, Setting up Metabase (`/metabase-setup`), Web Panel
  (`/web-panel`), Helm Chart Options.
- [ ] **Step 4: Run `docs-check.sh`.** Expected: only Web Panel, Overview and template-link FAILs remain.
  `grep -niE 'exactly|All Users' docs/metabase-setup.md` and `grep -niE 'first|before you' ` on the admin
  section show Review Focus 4 and 5 are covered.

### Task 3: Web Panel

**Files:** Create `docs/web-panel.md`.

- [ ] **Step 1: Verify** Google's current behavior for an existing client's secret (shown once? can a new one be
  added?), and the oauth2-proxy Google provider and cookie-secret pages.
- [ ] **Step 2: Write the page.** Title `# Web Panel`. Intro: what it is and who gets in (only people in a
  Metabase group, whatever `emailDomains` says). `## Turn it on`: the `values.yaml` snippet
  (`web.enabled: true`, `web.host`, `web.metabaseLinkUrl`), `emailDomains`, link `./helm.md#web`, DNS for the
  new address. `## Get a Google OAuth client`: the reuse path (open the client made for Metabase, add
  `https://<web-host>/oauth2/callback` as an Authorized redirect URI, get the secret per Step 1) and the
  from-scratch path (link to the Metabase page's Google section for creating a client, plus the redirect URI).
  `## Create the web panel's Secret`: `just create-web-secret <client-id>` (asks for the secret without showing
  it), or the `kubectl` command with the cookie secret line; then deploy.
- [ ] **Step 3: Run `docs-check.sh`.** Expected: only Overview and template-link FAILs remain.

### Task 4: Overview edits and template links

**Files:** Modify `docs/deployment.md`; in `../metrino-deploy`: `README.md`, `AGENTS.md`, `values.yaml`.

- [ ] **Step 1: `deployment.md`:** remove "Create the web frontend's Secret", "Create the Metabase API key" and
  "Rotating the Metabase API key". Template step 3: the web Secret line says it's only for the web panel and
  links to `./web-panel.md#create-the-web-panel-s-secret`. Template step 6 and the end of "Install the chart":
  "next, set up Metabase", linking to `./metabase-setup.md`. "Renewing Trino's certificate" mentions
  `just renew-tls` for template users. Prerequisites and Install the chart drop or reword any mention of the web
  frontend that now belongs on its page.
- [ ] **Step 2: Template links:** README's and AGENTS.md's `#create-the-metabase-api-key` links →
  `metabase-setup.html#create-the-metabase-api-key`; AGENTS.md step 9 says to finish Metabase's setup first,
  linking to `metabase-setup.html`; AGENTS.md step 5's web Secret mention links to `web-panel.html`;
  `values.yaml`'s link → `web-panel.html#get-a-google-oauth-client`.
- [ ] **Step 3: Run `docs-check.sh`** (expected: no FAIL lines, exit 0) and the template's `tests/run.sh`
  (expected: all ok).

### Task 5: The user's review, then commit

- [ ] **Step 1: Show the user the wording** of all three pages (the full new pages, and the Overview's changed
  sections including the template section from the earlier plan). Make their changes, re-running
  `docs-check.sh`.
- [ ] **Step 2: On approval, commit in metrino** on `agents-design-docs`, only the files this plan touched
  (`docs/deployment.md`, `docs/metabase-setup.md`, `docs/web-panel.md`, and `config.mts` staged with `git add -p`
  so only the sidebar lines go in): "Split the deployment docs and document Metabase and web panel setup".
- [ ] **Step 3: Commit and push the template's link updates** to `metrino/metrino-deploy` main: "Link to the new
  Metabase and web panel pages". (The user authorized publishing the template and changes to it.)
