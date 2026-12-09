# Terraform

This folder holds Terraform for running Metrino on a managed Kubernetes service. The full guides are in
`docs/cloud/`.

| Folder | What it contains |
|---|---|
| `aws/` | A VPC, an EKS cluster and Metrino |
| `gcp/` | A zonal GKE cluster and Metrino |
| `azure/` | A resource group, an AKS cluster and Metrino |
| `modules/metrino/` | What goes inside any cluster: an ingress controller with HTTPS, the Secrets and the chart |

**Not tested.** This code was written from the providers' documentation and has not been applied to a real
account. Run `terraform plan`, read it, and expect to fix small things. Please open a pull request with
anything you fix.

## Quick start

```bash
cd terraform/<aws|gcp|azure>
cp terraform.tfvars.example terraform.tfvars   # then edit it
terraform init
terraform plan
terraform apply
```

Then create DNS records for the `ingress_address` it prints, run `scripts/bootstrap-metabase.sh`, and follow the
guide for your cloud.

## Using the module on your own cluster

If you already have a cluster, call the module from your own configuration. Configure the `kubernetes` and
`helm` providers for that cluster first:

```hcl
module "metrino" {
  source = "github.com/metrino/metrino//terraform/modules/metrino"

  metabase_host = "metabase.example.org"
  web_host      = "metrino-web.example.org"
  acme_email    = "admin@example.org"
  rules_file    = "${path.module}/rules.rego"
}
```

## Safety

- The state file contains every Secret value Terraform sets. Store it in encrypted storage with restricted
  access (each `versions.tf` has a commented example) and never commit it. The `.gitignore` here excludes it and
  `terraform.tfvars`.
- Create the web site's OAuth client secret by hand with `kubectl` rather than passing it to Terraform.
- Terraform never holds the Metabase API key. It creates a placeholder, which `scripts/bootstrap-metabase.sh`
  replaces, and it ignores later changes to it.
- Limit the cluster's API address (`api_allowed_cidrs`) to your own network.
- The module installs Traefik, because the community ingress-nginx controller was retired in March 2026. After
  the first apply, pin `traefik_chart_version`.

## What it does not do

It does not buy a domain, create DNS records, set up Google sign-in, add people, or load your data sources and
dashboards. `docs/cloud/` lists each of those steps.
