# Deploying on a cloud

Metrino's Helm chart runs on any Kubernetes cluster. This section compares the places you can run it and
explains which steps can be automated. Step-by-step guides are available for [AWS](./aws),
[Google Cloud](./gcp) and [Azure](./azure).

## What Metrino needs from a cluster

| Need | Why | Notes |
|---|---|---|
| Kubernetes 1.29 or newer, on x86-64 nodes | The chart uses native sidecar containers | ARM nodes need ARM images, which the project does not publish |
| About 16 GB of memory per node | The Trino chart defaults to an 8 GB heap with no container limit, and Metabase, PostgreSQL and the other pods need memory too | Two nodes with 4 vCPU and 16 GB each is a sensible smallest setup. This comes from the chart's defaults, not from a measurement |
| Dynamic volumes | PostgreSQL, Metabase's own database, keeps its data on a volume | Built in on Google Cloud and Azure. AWS needs the EBS CSI add-on, which the Terraform installs |
| An ingress controller with HTTPS | The chart creates plain `Ingress` objects with no TLS section | The Terraform installs Traefik with Let's Encrypt. Another controller works if you copy its annotations into `ingress.annotations` and `web.ingressAnnotations` |
| Outbound internet access from the nodes | To pull images from `ghcr.io` and certificates from Let's Encrypt | |
| Two DNS names | One for Metabase and one for the documentation and admin site | You create these yourself |
| A Google OAuth client | The web site signs people in with Google | You create it in the Google Cloud Console |
| Google sign-in in Metabase | People sign in to Metabase with Google | You set it up in Metabase |
| Enforced network policies | Trino believes the user name in each request, so only the Metabase pod may reach it | The chart creates `NetworkPolicy` objects. See the warning below |

::: warning The cluster must enforce NetworkPolicy
Trino trusts the user name in every request, so the chart adds a `NetworkPolicy` that admits only the Metabase
pod. If the cluster's network plugin ignores `NetworkPolicy` objects, any pod could ask Trino for data as any
user. Each cloud enforces them only when told to: Amazon's VPC CNI needs its network policy feature, Google
Cloud needs Dataplane V2, and Azure needs a network policy engine. The Terraform in this repository turns the
right setting on for its cluster. If you use your own cluster, check it: start a throwaway pod in another
namespace, try to reach Trino's port, and confirm the connection is refused.
:::

## Choosing a platform

For Metrino the three large clouds are interchangeable, because the chart only needs Kubernetes. They differ in
cost, in setup effort and in which one your organization already has an agreement with.

| | Amazon Web Services | Google Cloud | Microsoft Azure |
|---|---|---|---|
| Managed Kubernetes | EKS | GKE (Standard) | AKS |
| Control plane fee | $0.10 per hour per cluster | $0.10 per hour, with a monthly credit that covers one zonal cluster | Free tier: no fee and no uptime guarantee. Standard tier: $0.10 per hour with an SLA |
| A 4 vCPU / 16 GB node (on demand, US) | About $0.20 per hour (`m7i.xlarge`) | About $0.13 per hour (`e2-standard-4`) | About $0.19 per hour (`D4s v5`) |
| Extra resources Terraform creates | A VPC, a NAT gateway and an IAM role for the disk driver | Very little. The defaults work | A resource group |
| Terraform in this repository | `terraform/aws` | `terraform/gcp` | `terraform/azure` |
| Terms for student data | Controlled by the customer. Read the agreement | Check the education terms in the agreement | Microsoft's terms name it a school official under FERPA |

The prices are indicative. [Cost](../cost) gives the sources and lists what they leave out.

### Other places to run it

| Option | Good for | Watch out for |
|---|---|---|
| A cluster that your district or a university already runs (Metrino was developed on one) | No new cloud bill, and the data stays in house | Someone must run Kubernetes, backups and upgrades |
| A smaller cloud with managed Kubernetes, such as DigitalOcean, Linode or OVH | Lower prices and simpler consoles | Check the data terms, the regions, and whether `NetworkPolicy` is enforced |
| One virtual machine running k3s | The cheapest pilot | A single machine is a single point of failure, and you manage its operating system |

The Terraform here covers the three large clouds. For any other platform, create the cluster your own way and
use `terraform/modules/metrino`, which needs only Kubernetes and Helm access.

## What can be automated

| Step | How | Where |
|---|---|---|
| Network, cluster and nodes | Terraform | `terraform/<cloud>/` |
| Ingress controller and HTTPS | Terraform | `terraform/modules/metrino` |
| The `metabase-api-key` placeholder and the web site's OAuth Secret | Terraform | `terraform/modules/metrino` |
| Installing Metrino from the published chart | Terraform | `terraform/modules/metrino` |
| First administrator, API key, Trino connection and groups | A script | `scripts/bootstrap-metabase.sh` |
| Dashboards and who may run raw SQL | An existing script | `metabase/deploy-dashboards.sh` |

These steps stay manual, because each needs a person, an account or a decision:

| Step | Why |
|---|---|
| Cloud account, billing and permissions | They belong to your organization |
| A domain name and DNS records | They belong to your organization |
| A Google OAuth client for the web site | You create it in the Google Cloud Console |
| Google sign-in inside Metabase | It is a Metabase admin setting |
| Adding people and putting them in groups | It is a decision for your district |
| The access rules file | It is a decision for your district. Start from `opa/rules.rego` |
| Catalog passwords | They are secrets that should stay out of Git and, where possible, out of Terraform state |

## Steps, in order

1. **Prepare.** Choose a cloud and a region. Get a domain and decide on two hostnames. Write your rules file.
   Install Terraform, `kubectl`, `jq` and your cloud's command-line tool.
2. **Create the infrastructure.** In `terraform/<cloud>/`, copy `terraform.tfvars.example` to `terraform.tfvars`
   and fill it in. Then run `terraform init`, `terraform plan` and `terraform apply`. Expect 15 to 25 minutes.
3. **Point DNS** at the address Terraform prints as `ingress_address`.
4. **Connect `kubectl`** with the command Terraform prints as `kubeconfig_command`, and wait for the pods to be
   ready.
5. **Bootstrap Metabase** with `scripts/bootstrap-metabase.sh`.
6. **Set up sign-in** in Metabase, then add people and groups.
7. **Add your data.** Put the catalogs in your chart values, the passwords in Secrets, and the access
   rules in your rules file.
8. **Check access** as a person in each role (see [Identity and access](../identity-and-access)).

## Keeping Terraform's state safe

Terraform records everything it creates in a state file, and that file contains the Secret values it was given.
Keep it in the cloud's own encrypted storage (each `versions.tf` has a commented example), limit who can read it,
and never commit it. A safer option is to leave the OAuth client secret out of Terraform and create that one
Secret by hand with `kubectl`, as the main deployment guide describes.

## Taking it down

`terraform destroy` removes the cluster and everything in it, including the application database. Export
anything you need first. On Google Cloud, set `deletion_protection = false` and apply before you destroy.
