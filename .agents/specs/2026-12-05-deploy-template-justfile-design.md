# Metrino deploy template: justfile setup and cloud login (revision)

Revises `2026-12-04-deploy-template-design.md`. That design stands except where this one replaces it: the
interactive `install.sh`, the CI service account created for the Deploy workflow, and the docs' example run.
The template repo at `../metrino-deploy` (not yet published) already implements the earlier design; this one is
built on top of it.

## Why

`install.sh` grew into a lot of machinery for a one-time job: prompts, a summary, marker lines that it rewrites
in two files, an "already installed" check, and the tests that stub `kubectl` and `gh` to cover all of it. The
user decided the setup should be plain: the person writes their names in one file, runs a few recipes once, and
the docs say what to run. Separately, the user prefers that CI log in to the cluster through the cloud
provider's own passwordless login (OIDC), using each provider's standard GitHub Actions, rather than a
long-lived kubeconfig the template creates.

## Decisions (the user's)

1. **No install script.** `install.sh`, its prompting and the marker lines go. Setup is justfile recipes plus
   the docs.
2. **Names in the justfile.** The app name and namespace are written by the person in the justfile; the Deploy
   workflow uses them too. (One place, my call below.)
3. **Setup recipes are for initial setup only,** and that's made clear: namespace creation and Secret creation.
4. **Flow:** edit the names, run the setup recipes, set up CI's login, commit, push, run Deploy.
5. **CI's login uses the cloud provider's standard actions** (AWS, Google Cloud, Azure). The docs and
   `AGENTS.md` link to them, and an agent should know to recommend the right one once it knows the provider.
6. **Nothing is set up in the workflow for them.** No commented-out provider blocks, no secrets written for them.
   The workflow links to the docs, and the action docs have the examples.
7. **A kubeconfig secret is a discouraged fallback,** with no recipe for it and only short documentation.

## Design

### Names: the top of the justfile (my call: only there)

```just
# Your deployment's names. Set them once, before running the setup recipes below. Changing them after the first
# deploy installs a second copy of Metrino instead of renaming the first.
app := "metrino"
namespace := "metrino"
# The Metrino version to deploy. To upgrade, change it and run the Deploy workflow.
metrino_version := "<pinned>"
```

The Deploy workflow installs `just` and runs `just deploy`, so it can't deploy to a different name than the
recipes created Secrets in. `check.yaml` already runs `just test`. The defaults (`metrino`) work as they are.
`just` is now required (it was optional); the docs' prerequisites say so.

### `values.yaml`

The marker comments go. The web addresses (`ingress.host`, `web.host`, `web.metabaseLinkUrl`) and the switches
(`ingress.enabled`, `web.enabled`) are edited by hand, each with a comment saying what to put there. The rest of
the file is unchanged, including the fix that keeps `trino:` commented out.

### Recipes

Two kinds, told apart in `just --list` by each recipe's comment. (My call: not just's `[group(...)]` attribute,
which needs just 1.27+, while Ubuntu's package is 1.21 and would refuse the whole file.)

- **Setup**, each with a comment starting `[setup, run once]`:
  - `create-namespace`
  - `create-login-secrets`, `create-shared-secret`, `create-tls-secret`: the same names and commands as
    metrino's justfile, but with no arguments, since they read `app` and `namespace`.
  - `create-web-secret client-id`: asks for the client secret without showing it.
  - Each one skips, with a "... already exists, skipping" line, when what it creates exists, so running one
    twice never replaces a working password or certificate.
- **day to day:** `test`, `template`, `deploy` (was `upgrade`; what the Deploy workflow runs; from a laptop it
  changes the live deployment), `rotate-api-key`, `renew-tls`.

Secret values reach `kubectl` through files or stdin, never as arguments, as before.

### The Deploy workflow and CI's login

- `workflow_dispatch` only, as before. It installs Helm and `just`, then runs `scripts/require-reachable.sh` and
  `just deploy`.
- **A login step that fails until the person replaces it,** with an error saying to set up how the workflow
  logs in to the cluster, linking to the docs section below. The step's comment links to the same section and
  says the step must be replaced. No commented-out provider steps. `id-token: write` isn't granted until they
  add it; the comment says the provider's docs explain it.
- `require-reachable.sh` keeps its diagnoses but drops the references to the template's kubeconfig (no
  `AGENTS.md` "get a new KUBECONFIG secret" section any more). A rejected login says to check the login step.
- The template repo can't deploy, since its login step always fails.

### Documentation of CI's login

One short section, in metrino's `docs/deployment.md` under the template steps ("Let GitHub log in to your
cluster"). Per provider, three links: the provider's GitHub Actions login action, GitHub's or the provider's
guide to trusting GitHub's OIDC tokens, and how to give that identity access to only Metrino's namespace.

- **AWS (EKS):** `aws-actions/configure-aws-credentials`, then `aws eks update-kubeconfig`; IAM role trust for
  GitHub; EKS access entries.
- **Google Cloud (GKE):** `google-github-actions/auth` and `google-github-actions/get-gke-credentials`;
  Workload Identity Federation; Kubernetes RBAC on GKE.
- **Azure (AKS):** `azure/login` and `azure/aks-set-context`; a federated credential; AKS access control.
- **The fallback, in two or three sentences:** if none of those fits (for example, a cluster your IT team runs),
  you can store a kubeconfig as a repository secret and write it to a file in the workflow. This is discouraged:
  it's a long-lived credential, it should only ever be a namespace-limited one (link to Kubernetes' service
  account docs), and never your own.

`AGENTS.md` has the same links, and tells the agent to ask which provider runs the cluster, recommend that
provider's actions, and, only when asked, write the login step in the person's repo from the action's docs. It
also says never to store the person's own kubeconfig as a secret. The README links to the docs section.

Every link is checked to return 200 when written.

### metrino's docs

`docs/deployment.md`'s template section becomes a short numbered list, replacing the example run:

1. Create your repo (Use this template, Private) and clone it.
2. Set the names at the top of the justfile, and your web addresses in `values.yaml`.
3. Run the setup recipes, once: `just create-namespace`, `just create-login-secrets`,
   `just create-shared-secret`, `just create-tls-secret`, and `just create-web-secret <client-id>` if you
   turned on the web frontend (with the Google OAuth link).
4. Let GitHub log in to your cluster (the section above).
5. Commit and push.
6. Run Deploy from the Actions tab, point DNS at the ingress, and create the Metabase API key.

Plus a line that `AGENTS.md` lets an AI coding agent help. Prerequisites add `just` as required for the template
path. Manual installation and After Installing stay; Upgrading's template sentence changes to `metrino_version`
in the justfile.

### What's removed from the template

`install.sh`, the marker functions (`read_marked`, `set_marked`, `installed_names`), `check_tools`,
`show_cluster`, `ci_kubeconfig`, `store_kubeconfig_secret`, `deploy/ci-access.yaml`,
`scripts/new-ci-kubeconfig.sh`, and their tests. The secret-creating functions stay as the recipes' code (in
`scripts/` if a recipe would be long), and keep their tests.

### Unchanged

The check workflow, the values lists and empty-section checks, the rules and their tests, the connector
example and its inert workflow, `.gitignore`, `.gitattributes`, and the requirement that the chart version be
pinned to a release with password auth, the key file and the OPA tests (still an open item).

## Anti-goals (added)

- The template creating or storing any credential for CI.
- A setup recipe that replaces an existing password or certificate when run again.

## Left to the builder

- Whether the secret-creation code lives in the justfile or in `scripts/` (with bats tests either way).
- The exact link targets, picked from the providers' current docs.
- Wording, following the earlier spec's audience rules.
