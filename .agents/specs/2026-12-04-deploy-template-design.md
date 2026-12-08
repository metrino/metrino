# Metrino deploy template: design

A GitHub template repository, `metrino/metrino-deploy`, that people turn into their own private repo to deploy
Metrino. It holds only their deployment: settings, access rules, secret setup, and the CI that installs the
published chart. Metrino's source stays in `metrino/metrino`.

## Intent

Deploying Metrino today means reading `docs/deployment.md` and running a dozen commands by hand, then keeping
a values file and a rules file somewhere. vt-cs-capstone shows what a real deployment repo grows into (values
file, rules and their tests, a justfile, a deploy workflow), but it is tied to VT Discovery: a self-hosted
runner, a custom Trino image for old CPUs, and Discovery hostnames.

The template gives anyone a working version of that repo in one click, private from the start, set up so that
a data analyst who is new to Kubernetes and Helm can get Metrino running, with or without an AI coding agent's
help.

### Audience

- **Primary:** data analysts deploying Metrino for their organization. Comfortable with data and SQL, not with
  Kubernetes or Helm. They may lean on an AI coding agent to do the work.
- **Secondary:** the AI coding agent itself, which reads `AGENTS.md` first.

Metrino is open source, so nothing in the template may be specific to the capstone's mentors or their school
district. Use generic wording ("your organization", `example.org`).

## Goals

- "Use this template" creates a **private** repo with no link back to the template (no fork network).
- One interactive install script does the one-time setup, with sensible defaults. It:
  - checks the tools and shows that `kubectl` reaches the cluster
  - asks for the names and credentials it needs
  - creates the namespace, the Secrets and CI's cluster access
  - writes the chosen names into the deploy workflow
- Deploys are manual: a person runs the deploy workflow from GitHub's Actions tab. Nothing deploys
  automatically when `main` changes. Pull requests and pushes run checks that need no cluster access.
- `AGENTS.md` lets an agent set the repo up and change it safely; `README.md` sells the features to a person and
  suggests trying agentic development.
- Works on any cloud provider (or on-prem cluster) whose Kubernetes API GitHub's hosted runners can reach, with
  the official Trino image.
- Upgrading Metrino is a one-line chart version change.

## Non-goals

- Building or modifying Metrino itself. The template consumes the published chart and images.
- Provisioning the cluster, ingress controller, DNS or certificates for Metrino's own hostnames.
- Automatic sync from the template to repos made from it. GitHub doesn't do this; the version pin is the
  update path.
- Cloud-specific passwordless login (OIDC) as the default. It's documented as a migration (see Approaches).
- Metabase dashboards as code (vt-cs-capstone's `metabase/`). Possible later; out of scope here.

## Anti-goals

These would make the template a failure even if it technically works:

- **A secret in git.** Kubeconfigs, passwords, certificates, API keys or OAuth client secrets committed to the
  repo, or printed in CI logs.
- **The template repo deploying itself,** or a pull request (including from outside contributors) getting
  cluster access.
- **Silent drift from the chart's lists.** Helm replaces lists rather than merging them, so a values file that
  sets `trino.initContainers.coordinator`, `trino.coordinator.additionalVolumes` or
  `trino.coordinator.additionalVolumeMounts` must repeat the chart's entries exactly. An out-of-date copy
  breaks the group sync or the API key quietly. Checks must catch it.
- **Jargon walls.** A README or `AGENTS.md` that assumes the reader knows Helm.
- **Wording specific to the capstone's mentors or their district.**

## Constraints

- The chart is published at `oci://ghcr.io/metrino/metrino/charts/metrino`, with its images on public GHCR.
  The packaged `values.yaml` already carries the identity image tag (`.github/workflows/publish-images.yaml`).
- The template depends on two chart changes that aren't released yet: Trino password auth and HTTPS
  (`feat/password-auth`: Secrets `trino-password`, `trino-internal-secret`, `trino-tls`) and the optional
  Metabase API key read from a file (`feat/metabase-key-file`). The template pins the first chart version
  that has both.
- At default settings the chart creates only namespaced resources (checked with `helm template`, with and
  without `prometheus.enabled`: NetworkPolicy, PodDisruptionBudget, ServiceAccount, Secret, ConfigMap,
  Service, Deployment, StatefulSet, PVC, test Pods). So a service account with the built-in `edit`
  ClusterRole, bound in one namespace, can install and upgrade it.
- The packaged chart contains `opa/policy.rego` but not `opa/tests/`, which holds the OPA test helpers
  (`helpers.rego`) that rules tests use. `helm/.helmignore` leaves it out. Decided: Metrino's chart will
  include it (see Changes to metrino).
- GitHub-hosted runners (`ubuntu-latest`). No self-hosted runner by default.

## Approaches

### Distributing the repo

| Approach | Trade-off |
|---|---|
| Fork | A fork of a public repo is always public and shares the parent's object network: commits pushed to a fork can be fetched through the parent by hash, even after deletion. Ruled out. |
| Clone and push to a new repo | Private and unlinked, but several git commands for a non-expert to get right. |
| **GitHub template repository** (picked) | One click, private, unlinked, starts from one commit. Never receives template updates, which the chart version pin makes mostly unnecessary. |

### How CI reaches the cluster

| Approach | Trade-off |
|---|---|
| **Kubeconfig in a GitHub secret** (picked as the default) | Works on any provider whose API GitHub's runners can reach. The install script creates a service account limited to Metrino's namespace and stores its kubeconfig. Long-lived token: a leak gives `edit` on that namespace until the token is deleted. |
| Each cloud's passwordless login (OIDC) | No long-lived token, but a different setup per provider (AWS, Google Cloud, Azure). |
| Self-hosted runner in their network | Needed when the API is private. One more thing to run and patch. |

Picked by the user: the kubeconfig secret by default, with comments in the deploy workflow and `AGENTS.md`
saying to migrate to the provider's passwordless login once the provider is known, and how, for AWS, Google
Cloud and Azure. A private API endpoint is the case for a self-hosted runner, mentioned in the same comments.

### When to deploy

| Approach | Trade-off |
|---|---|
| Deploy on every push to `main` | Hands-off, but a merged mistake goes straight to the live deployment, before a newcomer has learned what a change does. |
| **Manual, from the Actions tab** (picked by the user) | A person decides when each deploy happens, and every run is still logged in GitHub. A comment shows how to switch to deploying on push later. |

## Design

### Repo layout

```
README.md                       for people: what you get, quick start, try agentic development
AGENTS.md                       for agents: project overview, setup, rules (read first)
CLAUDE.md                       one line: @AGENTS.md
values.yaml                     the deployment's chart settings, commented
rules/rules.rego                who can read what (accessPolicy.rules)
rules/rules_test.rego           its tests
install.sh                      guided one-time setup (plain bash)
justfile                        day-to-day recipes; optional
deploy/ci-access.yaml           the CI service account, Role binding and token Secret
examples/connector-values.yaml  how to install a connector with the image below
connectors/example/Dockerfile   example connector image
templates/build-connector-image.yaml   the image workflow, kept out of .github/workflows on purpose
.github/workflows/deploy.yaml   deploys when a person runs it; holds the app name, namespace and chart version
.github/workflows/check.yaml    checks on pull requests and pushes
.gitignore                      kubeconfigs, keys, certificates, password files
```

### `install.sh`

The single entry point for first-time setup. Plain bash, so it doesn't need `just`; on Windows it runs in WSL,
as `docs/deployment.md` says. It's interactive: every question shows its default in brackets, and Enter takes
it. It changes nothing in the cluster until the person confirms a summary.

**Already installed?** The very first thing it does, before anything else, is read the app name and namespace
from the deploy workflow's `env:` block. If they're set, the repo has been installed before, so it prints
"Metrino is already installed as `<app>` in namespace `<namespace>`", says to change settings in `values.yaml` and
run the Deploy workflow, and exits. The script writes those names as its very last step, so a run that fails
partway doesn't count as installed and can be run again. Every create step also skips what already exists.
(My call: the names in the workflow mark the install, so the check needs no cluster access and works for a
teammate's fresh clone too.)

The steps, in order:

1. **Tools:** checks for `kubectl`, `helm`, `openssl` and `htpasswd`, printing a line for each. For anything
   missing, prints the install link and package name, as `docs/deployment.md` does, and stops. Notes whether
   the optional GitHub CLI (`gh`) is installed and signed in.
2. **Cluster:** shows that `kubectl` is configured. Prints the current context, the cluster's API address and
   its server version (from `kubectl version`). Asks "Install Metrino on this cluster? [Y/n]". If `kubectl`
   can't connect, points at the kubeconfig section of the deployment docs and stops. Also warns that the
   API address must be reachable from GitHub's runners for the Deploy workflow to work.
3. **Namespace:** asks, default `metrino`. If it already exists and isn't empty, warns and asks to confirm.
4. **App name:** asks, default `metrino`. Checks it's a valid Kubernetes name (lowercase letters, digits and
   hyphens), short enough that the chart's longer names derived from it stay under the limit.
5. **Metabase address:** asks for the hostname, such as `metabase.example.org`. Blank means no ingress for
   now, with Metabase reachable through `kubectl port-forward`; the script prints how.
6. **Web frontend:** asks "Set up the web frontend (docs and admin site, with Google sign-in)? [y/N]". If
   yes:
   - asks for its hostname
   - prints the redirect URI to register (`https://<web-host>/oauth2/callback`)
   - prints a link to the docs section that explains where to get the Google credentials:
     `https://metrino.github.io/metrino/deployment.html#create-the-web-frontend-s-secret`
   - asks for the client ID, and the client secret with input hidden
7. **Summary:** lists everything it will create and change. Asks "Go ahead? [Y/n]".
8. **Creates,** skipping anything that already exists:
   - the namespace
   - `trino-password`, `trino-internal-secret` and `trino-tls`, with the same commands as
     `docs/deployment.md` (the expanded justfile recipes from `metrino`)
   - `web-oauth2-proxy`, if chosen
   - the CI access from `deploy/ci-access.yaml`
9. **Writes `values.yaml`:** fills in the ingress and web settings by replacing marked placeholders, so
   there's no `yq` dependency (my call). It leaves the rest of the file alone.
10. **CI kubeconfig:** builds a kubeconfig from the service account's token, plus the API address and CA from
    the current context (`kubectl config view --minify --raw`).
    - If `gh` is available: asks "Store it as the KUBECONFIG secret in this GitHub repo? [Y/n]", then runs
      `gh secret set KUBECONFIG`.
    - Otherwise: prints it once, with where to paste it in GitHub's settings and a warning not to commit or
      share it.
    - Any temp file is deleted on exit. The kubeconfig is never written into the repo.
11. **Updates the deploy workflow:** writes the app name and namespace into its `env:` block. This is the
    install marker above.
12. **Next steps:**
    - commit and push `values.yaml` and the workflow
    - run the Deploy workflow from the repo's Actions tab
    - watch the pods start (`kubectl get pods -n <namespace>`)
    - point DNS at the ingress
    - finish Metabase's setup in the browser
    - create the Metabase API key and its Secret, with the command filled in

The Metabase API key stays a manual step after the first deploy, because Metabase has to be running to make
it. The chart doesn't need it to start.

### `deploy/ci-access.yaml`

As in vt-cs-capstone's `deploy/initial-deploy.yaml`, without the Namespace (the script creates it): a
ServiceAccount `github-deployer`, a RoleBinding to the built-in `edit` ClusterRole in the namespace, and a
`kubernetes.io/service-account-token` Secret for a token that doesn't expire. The script fills in the
namespace when it applies it. `edit` can read Secrets in that namespace; that is the cost of the default
approach, and the migration comments say so.

### `.github/workflows/deploy.yaml`

- **Trigger:** `workflow_dispatch` only. A person runs it from the Actions tab ("Run workflow") when they
  want to deploy. No `push` or `pull_request` trigger; a comment says how to add `push` to `main` later, once
  they're comfortable.
- **Settings in one visible place:** a top-level `env:` block holds `RELEASE_NAME` and `NAMESPACE`, empty in
  the template and filled in by `install.sh`, and `METRINO_VERSION`, the pinned chart version. The
  justfile and `check.yaml` read the same block, so there's one place to change each. A comment says
  `install.sh` sets the names, and how to change them by hand.
- **Fails early with a clear message** naming what's missing and pointing at `install.sh`, if `RELEASE_NAME`
  or `NAMESPACE` is empty or the `KUBECONFIG` secret isn't set.
- **`concurrency`:** one deploy at a time, without cancelling one in progress.
- **Permissions:** `contents: read` only.
- **No `environment:` by default.** Environments with protection rules (required reviewers before a deploy)
  need a paid GitHub plan in private repos. A commented-out `environment: production` line says what it adds
  and that it needs GitHub Pro, Team or Enterprise for a private repo. (My call.)
- **Steps:**
  1. Checkout.
  2. Set up Helm, pinned to a version.
  3. Write `secrets.KUBECONFIG` to `$RUNNER_TEMP` with mode 600 and export `KUBECONFIG`.
  4. `helm upgrade --install "$RELEASE_NAME" oci://ghcr.io/metrino/metrino/charts/metrino --version "$METRINO_VERSION" -n "$NAMESPACE" -f values.yaml --set-file accessPolicy.rules=rules/rules.rego --wait --timeout 10m`.
- **No `--atomic`:** a failed first install stays in the cluster where it can be inspected, instead of being
  removed.
- **Migration comment** at the cluster-access step: why to move to the provider's passwordless login, that it
  needs `permissions: id-token: write`, and which official actions to use: AWS
  (`aws-actions/configure-aws-credentials` with an IAM role, then `aws eks update-kubeconfig`), Google Cloud
  (`google-github-actions/auth` with Workload Identity Federation, then
  `google-github-actions/get-gke-credentials`), Azure (`azure/login` with a federated credential, then
  `azure/aks-set-context`). After migrating, delete the `KUBECONFIG` secret and the service account token.
  A self-hosted runner is the option when the cluster's API isn't reachable from the internet.
- **The template repo can't deploy:** its `RELEASE_NAME` and `NAMESPACE` are empty, so the early check stops it.

### `.github/workflows/check.yaml`

Runs on `pull_request` and on push. Needs no cluster access or secrets, so it is safe for pull requests from
anyone.

1. Pull the pinned chart (`helm pull ... --version "$METRINO_VERSION" --untar`), reading the version from the
   deploy workflow's `env:` block (with `yq`, which GitHub's Ubuntu runners include).
2. **Values lists check:** the vt-cs-capstone `check-values-lists.sh` logic, run against the pulled chart's
   `values.yaml`, for `values.yaml` and every file in `examples/`.
3. **Render:** `helm template` with `values.yaml` and the rules file, so a typo fails here and not in the
   deploy.
4. **Rules tests:** `opa test` on `rules/` with the pulled chart's `opa/policy.rego` and its test helpers in
   `opa/tests/` (see Changes to metrino).

### Connector image (inert)

For connectors that aren't in the official Trino image, such as a community plugin:

- **`connectors/example/Dockerfile`:** a small image that holds one plugin's files and, when run, copies them
  into a shared folder. The header comment says it's meant to run beside Trino (as an init container, a
  helper that runs before Trino starts) to install a connector. It also says the simpler option, downloading
  the plugin at startup pinned by sha256 (vt-cs-capstone's `deploy/examples/openapi-plugin-values.yaml`), is
  usually enough. The image is for clusters that can't reach the internet or that want the plugin baked in.
- **`examples/connector-values.yaml`:** the values that run that image as an init container on the coordinator
  and workers, with an `emptyDir` mounted at `/usr/lib/trino/plugin/<name>`. Because these are the lists Helm
  replaces, it repeats the chart's entries, matching the key-file version from `feat/metabase-key-file`. The
  check workflow covers it.
- **`templates/build-connector-image.yaml`:** builds `connectors/*/` and pushes
  `ghcr.io/<owner>/<name>:<short-sha>` using `GITHUB_TOKEN` with `packages: write`. It sits outside
  `.github/workflows/`, so GitHub never shows or runs it. The header comment says: to use it, move it into
  `.github/workflows/` and add a trigger (suggested: `workflow_dispatch`, or `push` with `paths:
  connectors/**`).
  - Packages pushed from a private repo are private, so the cluster needs a pull secret. The comment gives the
    `kubectl create secret docker-registry` command and the values key (`trino.imagePullSecrets`).
  - The tag then goes into `examples/connector-values.yaml`, or `values.yaml` once copied there.

### `justfile` (optional)

Shortcuts for people who have `just`. Each reads `RELEASE_NAME`, `NAMESPACE` and `METRINO_VERSION` from the
deploy workflow's `env:` block, so they always match what CI deploys:

- `install`: runs `install.sh`.
- `template`: `helm template`, for previewing what a change renders.
- `upgrade`: a `helm upgrade` from the person's own machine, the same command as the Deploy workflow, for
  when GitHub can't reach the cluster. Commented as affecting the live deployment.
- `test`: runs the check workflow's checks locally, using docker for `opa` and `yq` as vt-cs-capstone does.
- `rotate-api-key key`, `renew-tls`: the After Installing steps from `docs/deployment.md`.

### `AGENTS.md` (and `CLAUDE.md` importing it)

Written for an agent, so it can guide a non-expert:

- **What Metrino is,** in plain words. Metabase dashboards on top of Trino, which queries the organization's
  data sources. Each person sees only what their Metabase group is allowed to read. The parts the chart runs:
  Metabase and its database, Trino, the access policy (OPA), the reverse proxy and group sync, and optionally
  the web frontend and Prometheus. Links to the Metrino docs site.
- **What this repo is,** and what each file does (the layout above).
- **First-time setup checklist:**
  1. Make the repo private, if it isn't.
  2. Install the tools.
  3. Get a kubeconfig, with the provider links from `docs/deployment.md`.
  4. Run `install.sh`, and commit what it changed.
  5. Check that the `KUBECONFIG` secret is set in GitHub.
  6. Set up DNS and the ingress controller.
  7. Run the Deploy workflow from the Actions tab.
  8. Create the Metabase API key.
- **How deploys work:** deploys are manual, from the Actions tab. The check workflow runs on pull requests and
  pushes. Upgrading Metrino means changing `METRINO_VERSION` in the deploy workflow and running it.
- **Rules for agents:**
  - Never commit or print secrets, kubeconfigs or keys.
  - Ask the person before running anything that changes the cluster (`install.sh`, `helm upgrade`,
    `kubectl create/apply/delete`).
  - Keep the chart's list entries when editing those lists, and run `just test` or the checks.
  - Don't move the connector image workflow into `.github/workflows/` unless asked.
  - Explain Kubernetes terms in plain words to the person.
  - Keep wording generic.
- **Next step once the provider is known:** the passwordless login migration, with the same per-provider
  pointers as the workflow comment.

### `README.md`

For a person deciding whether to use it and getting started:

- **Features:** private one-click setup, a guided interactive install, one-click deploys from GitHub's Actions
  tab, checks on pull requests, access rules with tests, one-line upgrades, optional custom connectors.
- **Quick start:**
  1. "Use this template", choosing Private.
  2. Clone it.
  3. Run `./install.sh` and answer its questions.
  4. Commit and push what it changed.
  5. Run the Deploy workflow from the Actions tab.
- **Requirements** and the links to get a kubeconfig.
- **Try agentic development:** open the repo in an AI coding agent such as Claude Code. It reads `AGENTS.md`
  and can walk you through setup and changes, like adding a data source or a group's access rule. You review
  and approve what it runs.
- **Pointers to Metrino's docs** for anything deeper.

## Changes to metrino

The template needs one change in `metrino`, decided by the user:

- **Package the OPA policy tests with the chart.** Remove `opa/tests/` from `helm/.helmignore`, so the
  published chart includes `opa/tests/` (including `helpers.rego`) next to `opa/policy.rego`. Deployments
  can then test their rules against the exact policy version they install.
  - This is safe: `helm/templates/opa-configmap.tpl` loads only `opa/*.rego` (`.Files.Glob "opa/*.rego"`),
    so the tests never reach the cluster's policy ConfigMap.
  - Keep `opa-web/tests/` excluded: nothing outside `metrino` tests the web OPA's policy.
  - The chart grows by a few kilobytes, which Helm also stores in each release's record. That's negligible.

## Changes to metrino's docs

Requested by the user, so this overrides `AGENTS.md`'s rule against agents writing new sections in `docs/`.
Keep the user's casual, second-person style and the audience rules above.

`docs/deployment.md` leads with the template as the recommended way, and keeps the manual steps after it for
people who don't want it:

- **Deployment Overview:** the intro and Prerequisites stay as they are, including Getting a Kubeconfig.
  Prerequisites gains a line noting that a GitHub account is needed for the template.
- **New `## Using the deploy template (recommended)`,** before the manual steps:
  - What the template is and why it's recommended (a private copy of a ready-made deployment repo, a guided
    install, one-click deploys from GitHub), with a link to `https://github.com/metrino/metrino-deploy`.
  - `### Create your repo`: click "Use this template", choose Private, then clone it. Show the
    `git clone` command with placeholders. Say why Private matters (your settings and access rules stay
    yours) and that a fork won't work, because forks of public repos are public.
  - `### Run the install script`: `./install.sh`, and that it asks a few questions with defaults. Show the
    example run below. Say that running it again only reports that Metrino is already installed.
  - `### Deploy`: commit and push what the script changed, then run the Deploy workflow from the Actions
    tab ("Run workflow"). Then point DNS at the ingress, and create the Metabase API key (link to that
    section, which stays shared by both paths).
  - A short note that the repo's `AGENTS.md` lets an AI coding agent help with setup and changes.
- **The existing `## Installation` becomes `## Manual installation`,** unchanged apart from a sentence
  saying it's the same thing the template's script does, step by step. Its "Create the Metabase API key"
  step and `## After Installing` stay as they are. After Installing gains a sentence that template users
  upgrade by changing `METRINO_VERSION` in their Deploy workflow and running it.
- **`docs/index.md` or `getting-started.md`:** if either points people at deploying, point it at the
  template. Check both; change only links and a sentence.

Example run for the docs, which is also the script's expected output (exact wording may change in
implementation; keep the docs in step with the script):

```
$ ./install.sh
Metrino install

Checking tools...
  ✓ kubectl
  ✓ helm
  ✓ openssl
  ✓ htpasswd
  ✓ gh (signed in as your-github-user)

Checking your cluster...
  Context:  my-cluster
  Address:  https://203.0.113.10:6443
  Version:  v1.33.4
  GitHub's runners must be able to reach this address for the Deploy workflow to work.
Install Metrino on this cluster? [Y/n]

Namespace [metrino]:
App name [metrino]:
Metabase web address, e.g. metabase.example.org (blank for none yet): metabase.example.org

Set up the web frontend (docs and admin site, with Google sign-in)? [y/N] y
Web frontend address, e.g. metrino.example.org: metrino.example.org
  You need a Google OAuth client. Here's where to get one:
    https://metrino.github.io/metrino/deployment.html#create-the-web-frontend-s-secret
  Add this as its authorized redirect URI:
    https://metrino.example.org/oauth2/callback
Google client ID: 1234567890-abc.apps.googleusercontent.com
Google client secret (hidden):

This will:
  - create the namespace metrino
  - create Trino's Secrets: trino-password, trino-internal-secret, trino-tls
  - create the web-oauth2-proxy Secret
  - create a github-deployer account that the Deploy workflow uses
  - store its kubeconfig as the KUBECONFIG secret in your-github-user/metrino-deploy
  - set the Metabase and web frontend addresses in values.yaml
  - set the app name and namespace in .github/workflows/deploy.yaml
Go ahead? [Y/n]

  ✓ namespace metrino
  ✓ trino-password
  ✓ trino-internal-secret
  ✓ trino-tls (valid for 825 days)
  ✓ web-oauth2-proxy
  ✓ github-deployer
  ✓ KUBECONFIG secret
  ✓ values.yaml
  ✓ .github/workflows/deploy.yaml

Done! Next steps:
  1. Commit and push the changes:
       git add values.yaml .github/workflows/deploy.yaml
       git commit -m "Install Metrino" && git push
  2. Run the Deploy workflow from your repo's Actions tab.
  3. Point metabase.example.org and metrino.example.org at the address from:
       kubectl get ingress -n metrino
  4. Open Metabase, finish its setup, and create an API key:
       https://metrino.github.io/metrino/deployment.html#create-the-metabase-api-key
```

And running it again:

```
$ ./install.sh
Metrino is already installed as metrino in namespace metrino.
To change its settings, edit values.yaml and run the Deploy workflow from the Actions tab.
```

## Left to the builder

- Exact Helm, OPA, yq and action versions to pin, and their update path. My call: pin everything, and mention
  Renovate (which can update `METRINO_VERSION` in the deploy workflow with a regex manager) in `AGENTS.md` without setting it up.
- The first `values.yaml`:
  - Ingress on, with a placeholder host.
  - Web frontend and Prometheus off, with commented examples to turn them on.
  - No sample connectors.
  - A commented example catalog using a Secret for its password.
- The starter `rules/rules.rego`: Administrators only, plus a commented example group, based on metrino's
  `opa/rules.rego`.
- Wording of comments and docs, following the audience rules above.

## Open items

- **vt-cs-capstone's values must be updated** once `feat/metabase-key-file` is released. Its
  `deploy/discovery-values.yaml` and `deploy/examples/openapi-plugin-values.yaml` repeat the coordinator's
  `metabase-sync` entry with the old `METABASE_API_KEY` from a `secretKeyRef`, and they'll need the key-file
  version, or their list check fails.
- **Which chart version to pin:** the first release containing both `feat/password-auth` and
  `feat/metabase-key-file`.
