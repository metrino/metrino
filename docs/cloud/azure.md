# Deploying on Azure

This guide runs Metrino on Azure Kubernetes Service (AKS). Read [Deploying on a cloud](./) first for what
Metrino needs and which steps stay manual.

::: warning Untested
`terraform/azure` has not been applied against a real subscription. Run `terraform plan` and read it before you
apply.
:::

## What Terraform creates

| Resource | Purpose |
|---|---|
| A resource group | Holds everything below |
| An AKS cluster on the Free tier, with a node pool (by default two `Standard_D4s_v5` nodes, each with 4 vCPU and 16 GB) and an Azure network policy engine | Where Metrino runs. The engine makes the cluster enforce NetworkPolicy |
| A Traefik ingress controller behind an Azure load balancer, with Let's Encrypt certificates | Public HTTPS for Metabase and the web site |
| The `metabase-api-key` placeholder Secret and, optionally, the web site's OAuth Secret | The pods that read them do not start without them |
| The Metrino chart, from `oci://ghcr.io/metrino/metrino/charts/metrino` | The application |

Azure also creates a second resource group for the nodes and disks. AKS manages it, so do not edit it.

## Before you start

- An Azure subscription, and the Azure CLI signed in with `az login`. `az account show` should list the
  subscription you mean to use. You need the right to create resource groups and clusters.
- Terraform 1.6 or newer, `kubectl`, `jq` and the Azure CLI.
- Two hostnames in a domain you control.
- Your rules file.

## Steps

```bash
cd terraform/azure
cp terraform.tfvars.example terraform.tfvars   # set subscription_id and the rest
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
az aks get-credentials --resource-group metrino-rg --name metrino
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

- **Free and Standard tiers.** The Free tier has no per-cluster fee and no uptime guarantee for the control
  plane. Set `sku_tier = "Standard"` for a financially backed SLA and a small hourly fee.
- **The network plugin is fixed at creation.** Changing it later means recreating the cluster.
- **Managed database.** The chart runs PostgreSQL inside the cluster. For backups and failover, consider
  Azure Database for PostgreSQL.
- **TLS elsewhere.** AKS also offers an application routing add-on and Application Gateway. To use one, replace
  Traefik and put its annotations in `ingress.annotations` and `web.ingressAnnotations`.
- **Terms for student data.** Microsoft's data protection terms say it acts as a school official under FERPA when
  it handles education records. Your district should still review the agreement itself.

## Taking it down

```bash
terraform destroy
```

This deletes the database.
