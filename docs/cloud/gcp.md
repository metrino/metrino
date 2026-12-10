# Deploying on Google Cloud

This guide runs Metrino on Google Kubernetes Engine (GKE). Read [Deploying on a cloud](./) first for what
Metrino needs and which steps stay manual.

::: warning Untested
`terraform/gcp` has not been applied against a real project. Run `terraform plan` and read it before you apply.
:::

## What Terraform creates

| Resource | Purpose |
|---|---|
| A zonal GKE Standard cluster with Dataplane V2, and a node pool (by default two `e2-standard-4` nodes, each with 4 vCPU and 16 GB) | Where Metrino runs. GKE's monthly free credit covers a zonal cluster, and Dataplane V2 makes the cluster enforce NetworkPolicy |
| A Traefik ingress controller behind a Google load balancer, with Let's Encrypt certificates | Public HTTPS for Metabase and the web site |
| The `metabase-api-key` placeholder Secret and, optionally, the web site's OAuth Secret | The pods that read them do not start without them |
| The Metrino chart, from `oci://ghcr.io/metrino/metrino/charts/metrino` | The application |

The Terraform uses the default network and the default disk class, which keeps it short. Google Cloud needs no
extra disk driver.

## Before you start

- A Google Cloud project with billing turned on, and the `gcloud` command-line tool signed in with
  `gcloud auth application-default login`. You need the right to enable APIs and create clusters.
- Terraform 1.6 or newer, `kubectl`, `jq` and `gcloud`. To use `kubectl` with GKE you also need the
  `gke-gcloud-auth-plugin`: `gcloud components install gke-gcloud-auth-plugin`.
- Two hostnames in a domain you control.
- Your rules file.

## Steps

```bash
cd terraform/gcp
cp terraform.tfvars.example terraform.tfvars   # then edit it
terraform init
terraform plan
terraform apply
```

In `terraform.tfvars`, set `api_allowed_cidrs` to your own address. With an empty list, every address can reach
the cluster's API, although it still requires credentials.

When it finishes:

1. Create an `A` record from each of your two hostnames to **`ingress_address`**, which is an IP address.
2. Run **`kubeconfig_command`**, then check the pods:

```bash
gcloud container clusters get-credentials metrino --zone us-central1-a --project <project id>
kubectl get pods -n metrino
```

3. Bootstrap Metabase from the repository root, then finish in Metabase by setting up Google sign-in, people
   and groups:

```bash
CATALOG=<your trino catalog> ADMIN_EMAIL=<admin email> sh scripts/bootstrap-metabase.sh
```

## Check that Trino is protected

From a pod in a different namespace, Trino's port must refuse the connection:

```bash
kubectl run probe --rm -it --restart=Never --image=busybox -n default -- \
  wget -qO- -T 5 http://metrino-trino.metrino.svc:8080/v1/info
```

The request should time out. If it prints JSON, `NetworkPolicy` is not being enforced. Do not load real data
until this is fixed.

## Notes

- **One zone.** A zonal cluster stops if its zone fails. A regional cluster survives a zone failure, but the free
  credit does not cover it, and `google_container_cluster.location` would become a region.
- **Autopilot** bills by the resources the pods request instead of by node. Trino's large heap makes that less
  predictable, so this guide uses Standard.
- **Managed database.** The chart runs PostgreSQL inside the cluster. For backups and failover, consider
  Cloud SQL.
- **TLS at the load balancer.** Google's own Ingress controller can issue managed certificates. To use it,
  replace Traefik and put its annotations in `ingress.annotations` and `web.ingressAnnotations`.

## Taking it down

Set `deletion_protection = false` in `terraform.tfvars`, run `terraform apply`, then:

```bash
terraform destroy
```

This deletes the database.
