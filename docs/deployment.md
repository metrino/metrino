---
outline: [2, 3]
---

# Deployment Overview

This application is packaged as a [Helm Chart](https://helm.sh/docs/topics/charts/) that is to be installed on a [Kubernetes Cluster](https://kubernetes.io/docs/concepts/architecture/). If you don't have a cluster yet, [Working with Your Cluster](./cluster-tools.md) explains how to get one.

This guide describes the way we recommend deploying Metrino, but it's an opinionated one. There are plenty of other ways to deploy and manage a Helm chart, and if your organization already has its own, you can use the chart with those instead.

## Prerequisites

For installation, you will need to have:

- [`kubectl`](https://kubernetes.io/docs/reference/kubectl/) (Pronounced "Kube Control")
- [`helm`](https://helm.sh/docs/intro/install/)
- [`openssl`](https://www.openssl.org/), which is already installed on most Linux and macOS machines
- [`htpasswd`](https://httpd.apache.org/docs/current/programs/htpasswd.html), which comes in the `apache2-utils` package on Debian/Ubuntu and the `httpd-tools` package on Fedora/RHEL. macOS already has it.
- [`just`](https://just.systems/man/en/packages.html), which the [deploy template](#using-the-deploy-template-recommended) needs. It's optional for a [manual installation](#manual-installation), where you can use our justfile to create the Secrets.
- A [GitHub](https://github.com) account, if you use the [deploy template](#using-the-deploy-template-recommended)

The commands on this page are written for a Linux or macOS terminal. On Windows, you can run them in [WSL](https://learn.microsoft.com/en-us/windows/wsl/install).

### Getting a Kubeconfig

You will also need a [Kubeconfig](https://kubernetes.io/docs/concepts/configuration/organize-cluster-access-kubeconfig/) file, which tells `kubectl` and `helm` how to connect to your cluster. How you get this file depends on where your cluster is hosted, and [Connecting to your cluster](./cluster-tools.md#connecting-to-your-cluster) explains how for each cloud provider. If your IT team runs the cluster, ask them for a kubeconfig file instead.

To check that it works, run `kubectl version`. If it lists a "Server Version", you're connected.

## Using the deploy template (recommended)

The easiest way to deploy Metrino is with our [deploy template](https://github.com/metrino/metrino-deploy). It's a ready-made repo for your deployment, with a values file, access rules and their tests, a justfile with the setup commands, and a GitHub Actions workflow that deploys Metrino when you click a button. You make your own private copy of it, and from then on any change to your deployment is just a change to your repo.

1. **Create your repo.** On the [template's page](https://github.com/metrino/metrino-deploy), click **Use this template** > **Create a new repository**, and choose **Private**. Your repo will hold your settings and who can read which data, so it should stay yours. Forking won't work for this, since a fork of a public repo is always public. Then clone it:

   ```
   git clone https://github.com/<your-github-user>/<your-repo>.git
   cd <your-repo>
   ```

2. **Set your names and web addresses.** At the top of the `justfile`, `app` is the name Metrino's parts get in your cluster, and `namespace` is the separate area of the cluster that holds them. `metrino` works fine for both, so you can leave them as they are. Then, in `values.yaml`, fill in Metabase's web address under `ingress`. Each line has a comment saying what goes there. You can leave the `web` section off for now; the [web panel](./web-panel.md) is optional, and you can turn it on later.

3. **Run the setup recipes, once.** These create the namespace and the Secrets (passwords and a certificate stored in your cluster) that Metrino needs. They're only for the first install. If you run one again, it skips whatever already exists, so it never replaces a working password.

   ```
   just create-namespace
   just create-login-secrets
   just create-shared-secret
   just create-tls-secret
   ```

   If you're turning on the [web panel](./web-panel.md) now, it needs one more Secret. Its page explains how to [create it](./web-panel.md#create-the-web-panel-s-secret).

4. **Let GitHub log in to your cluster,** as described [below](#let-github-log-in-to-your-cluster). The Deploy workflow stops at its "Log in to your cluster" step until you do.

5. **Commit and push** your changes:

   ```
   git add justfile values.yaml .github/workflows/deploy.yaml
   git commit -m "Set up Metrino" && git push
   ```

6. **Deploy.** Go to your repo's **Actions** tab, choose **Deploy**, and click **Run workflow**. Deploys only happen when you run it, so you can merge changes and deploy them when you're ready. It can take a few minutes for everything to start, and you can check on it with `kubectl get pods -n <namespace>` (or one of the other tools in [Looking inside your cluster](./cluster-tools.md#looking-inside-your-cluster)). Once it's running, point your web addresses at the address from `kubectl get ingress -n <namespace>` (see [Install the chart](#install-the-chart) for what the ingress needs), and move on to [setting up Metabase](./metabase-setup.md).

Your repo also has an `AGENTS.md` file, which lets an AI coding agent like [Claude Code](https://claude.com/claude-code) help you with the setup, and with changes later on, like adding a data source or giving a group access to a table.

### Let GitHub log in to your cluster

The Deploy workflow runs on GitHub's computers, so it needs a way to log in to your cluster. The best way is your cloud provider's passwordless login (OIDC), where GitHub proves to your provider which repo is asking, so there's no password to store or leak. Replace the "Log in to your cluster" step in `.github/workflows/deploy.yaml` with your provider's login actions (their docs have examples), and add `id-token: write` under `permissions`. Then give that login access to only Metrino's namespace.

| Provider | Login actions | Trusting GitHub | Access to one namespace |
|---|---|---|---|
| AWS (EKS) | [`configure-aws-credentials`](https://github.com/aws-actions/configure-aws-credentials), then `aws eks update-kubeconfig` | [OpenID Connect in AWS](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws) | [EKS access entries](https://docs.aws.amazon.com/eks/latest/userguide/access-entries.html) |
| Google Cloud (GKE) | [`auth`](https://github.com/google-github-actions/auth) and [`get-gke-credentials`](https://github.com/google-github-actions/get-gke-credentials) | [Workload Identity Federation](https://docs.cloud.google.com/iam/docs/workload-identity-federation-with-deployment-pipelines) | [Role-based access control](https://docs.cloud.google.com/kubernetes-engine/docs/how-to/role-based-access-control) |
| Azure (AKS) | [`azure/login`](https://github.com/Azure/login) and [`aks-set-context`](https://github.com/Azure/aks-set-context) | [OpenID Connect with Azure](https://learn.microsoft.com/en-us/azure/developer/github/connect-from-azure-openid-connect) | [Entra ID authorization](https://learn.microsoft.com/en-us/azure/aks/entra-id-authorization) |

If none of these fits, for example if your IT team runs the cluster, you can save a kubeconfig as a [repository secret](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets) and have the login step write it to a file. We don't recommend it: it's a password that doesn't expire, so anyone who gets it can change your deployment. If you do, only use one for a [service account](https://kubernetes.io/docs/concepts/security/service-accounts/) that can change nothing but Metrino's namespace, never your own.

GitHub's computers also need to be able to reach your cluster's address. If it's only reachable inside your network, you'll need a [self-hosted runner](https://docs.github.com/en/actions/concepts/runners/self-hosted-runners) there instead.

## Manual installation

If you'd rather not use the template, here's how to do each step yourself.

In the commands below, replace anything in angle brackets, like `<namespace>`, with your own value. `<namespace>` and `<app-name>` are names you pick yourself, and `metrino` works fine for both.

### Create a namespace

A namespace keeps all of Metrino's parts together, separate from anything else running on your cluster:

```
kubectl create namespace <namespace>
```

### Create Trino's Secrets

Trino requires a password from everything that connects to it, and it only accepts passwords over HTTPS. Before installing, you will need to create a few [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/) for this, which is how Kubernetes stores passwords and keys. Trino and Metabase won't start until they exist. You don't need to write down these passwords, since Metrino reads them straight from the Secrets.

- `trino-password`: the passwords for Trino's two accounts, `metabase` (used by Metabase) and `prometheus` (used by Prometheus), plus a password file Trino checks them against
- `trino-internal-secret`: a secret Trino's nodes use to trust each other
- `trino-tls`: a self-signed certificate for Trino's HTTPS

You can either download our justfile and let `just` create them for you, or run the commands yourself. Either way, `<app-name>` has to be the same name you use with `helm install` below, since the certificate is only valid for Trino's Service, which is named after it.

Using just:

```
curl -fsSLO https://raw.githubusercontent.com/metrino/metrino/main/justfile
just create-login-secrets <namespace>
just create-shared-secret <namespace>
just create-tls-secret <namespace> <app-name>
```

Without just, set your namespace and app name first, since the commands below use them:

```
NAMESPACE=<namespace>
APP_NAME=<app-name>
```

Then create the passwords:

```
METABASE_PASSWORD=$(openssl rand -base64 24)
PROMETHEUS_PASSWORD=$(openssl rand -base64 24)
echo "$METABASE_PASSWORD" | htpasswd -i -B -C 10 -c password.db metabase
echo "$PROMETHEUS_PASSWORD" | htpasswd -i -B -C 10 password.db prometheus
kubectl create secret generic trino-password -n "$NAMESPACE" \
  --from-literal=metabase="$METABASE_PASSWORD" \
  --from-literal=prometheus="$PROMETHEUS_PASSWORD" \
  --from-file=password.db=password.db
rm password.db
```

Then the secret Trino's nodes share:

```
kubectl create secret generic trino-internal-secret -n "$NAMESPACE" \
  --from-literal=INTERNAL_SHARED_SECRET="$(openssl rand -base64 24)"
```

Then the certificate. Trino's Service is named `<app-name>-trino`, unless your app name is just `trino`, in which case it's named `trino` and you should set `TRINO_HOST=trino` instead:

```
TRINO_HOST="$APP_NAME-trino"
openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj "/CN=trino" \
  -addext "subjectAltName=DNS:$TRINO_HOST,DNS:$TRINO_HOST.$NAMESPACE,DNS:$TRINO_HOST.$NAMESPACE.svc,DNS:$TRINO_HOST.$NAMESPACE.svc.cluster.local,DNS:localhost" \
  -keyout trino.key -out trino.crt
cat trino.key trino.crt > trino.pem
kubectl create secret generic trino-tls -n "$NAMESPACE" \
  --from-file=trino.pem --from-file=trino.crt
rm trino.key trino.crt trino.pem
```

### Install the chart

Your settings for the chart go in a values file. To reach Metabase from outside the cluster, it needs to turn on the [ingress](./helm.md#ingress) with the web address you want Metabase to have, like `metabase.example.org`. Save this as `values.yaml`:

```yaml
ingress:
  enabled: true
  host: <metabase-host>
```

For the ingress to work, your cluster needs an [ingress controller](https://kubernetes.io/docs/concepts/services-networking/ingress-controllers/), and the web address needs to point at it. If you're not sure about either, ask whoever manages your cluster. The rest of the chart's settings, like the [access rules](./helm.md#accesspolicy), the [web panel](./web-panel.md) and [direct access to Trino](./direct-access.md), are listed in the [Helm Chart Options](./helm.md).

You'll also need a rules file, which says which Metabase groups can read which data. Without one, only Metabase's Administrators can read anything. [Open Policy Agent](./opa.md) explains how to write one; save it as `rules.rego`.

Then install the chart:

```
helm install <app-name> oci://ghcr.io/metrino/metrino/charts/metrino -n <namespace> -f values.yaml \
  --set-file accessPolicy.rules=rules.rego
```

It can take a few minutes for everything to start. You can check on it with `kubectl get pods -n <namespace>`, where every pod should eventually say `Running`. [Looking inside your cluster](./cluster-tools.md#looking-inside-your-cluster) has other tools you can use to check on it too. You can then find the host/URL you can access your deployment at:

```
kubectl get ingress -n <namespace>
```

Once Metabase opens in your browser, the next step is [setting up Metabase](./metabase-setup.md).

## After Installing

### Upgrading

If you use the deploy template, change `metrino_version` at the top of your repo's `justfile` to the new version, commit and push, and run the Deploy workflow. Otherwise, to change your settings or move to a newer version of the chart, run `helm upgrade` with the same app name, values file and rules file (if you leave out the rules file, only Administrators will be able to read anything):

```
helm upgrade <app-name> oci://ghcr.io/metrino/metrino/charts/metrino -n <namespace> -f values.yaml \
  --set-file accessPolicy.rules=rules.rego
```

### Renewing Trino's certificate

The certificate lasts 825 days. If you used the deploy template, you can renew it by running `just renew-tls` from your repo, which does all of the steps below for you. Otherwise, to renew it, delete the `trino-tls` Secret, create it again the same way as in [Create Trino's Secrets](#create-trino-s-secrets), and then restart Trino, Metabase and Prometheus (if you turned it on).:

```
kubectl delete secret trino-tls -n <namespace>
# create trino-tls again here, with just or the commands above
kubectl rollout restart deployment/<app-name>-trino-coordinator -n <namespace>
kubectl rollout restart deployment/metabase-deployment -n <namespace>
kubectl rollout restart deployment/<app-name>-prometheus-server -n <namespace>
```
