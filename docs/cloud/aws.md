# Deploying on AWS

This guide runs Metrino on Amazon EKS. Read [Deploying on a cloud](./) first for what Metrino needs and which
steps stay manual.

## What Terraform creates

| Resource | Purpose |
|---|---|
| A VPC with two public and two private subnets, and one NAT gateway | The nodes sit in private subnets and reach the internet through the NAT gateway |
| An EKS cluster with a managed node group (by default two `m7i.xlarge` nodes, each with 4 vCPU and 16 GB) | Where Metrino runs |
| The cluster add-ons: DNS, networking with NetworkPolicy enforcement turned on, and the EBS disk driver with its IAM role | The database needs a disk, and Trino's protection needs enforced policies |
| A Traefik ingress controller behind an AWS load balancer, with Let's Encrypt certificates | Public HTTPS for Metabase and the web site |
| The `metabase-api-key` placeholder Secret and, optionally, the web site's OAuth Secret | The pods that read them do not start without them |
| The Metrino chart, from `oci://ghcr.io/metrino/metrino/charts/metrino` | The application |

## Before you start

- An AWS account and credentials that the AWS CLI can use. `aws sts get-caller-identity` should work. The
  credentials need the right to create VPCs, EKS clusters, IAM roles and load balancers.
- Terraform 1.6 or newer, `kubectl`, `jq` and the AWS CLI.
- Two hostnames in a domain you control, for example `metabase.example.org` and `metrino-web.example.org`.
- Your rules file. Start from `opa/rules.rego`.

## Steps

```bash
cd terraform/aws
cp terraform.tfvars.example terraform.tfvars   # then edit it
terraform init
terraform plan
terraform apply
```

In `terraform.tfvars`, set `api_allowed_cidrs` to your own address. The default allows every address to try to
reach the cluster's API.

When it finishes, Terraform prints three outputs:

1. **`ingress_address`** is a hostname for AWS's load balancer. Create a `CNAME` record from each of your two
   hostnames to it. If it says "pending", run `kubectl get svc -n traefik` after a minute.
2. **`kubeconfig_command`** connects `kubectl` to the cluster. Run it, then check the pods:

```bash
aws eks update-kubeconfig --region us-east-1 --name metrino
kubectl get pods -n metrino
```

3. **`next_steps`** lists the remaining manual steps.

Next, bootstrap Metabase from the repository root:

```bash
CATALOG=<your trino catalog> ADMIN_EMAIL=<admin email> sh scripts/bootstrap-metabase.sh
```

Then finish in Metabase: set up Google sign-in, add people and put them in groups. To add your data sources, put
them in `extra_values` (see `terraform.tfvars.example`) and apply again.

## Check that Trino is protected

From a pod in a different namespace, Trino's port must refuse the connection:

```bash
kubectl run probe --rm -it --restart=Never --image=busybox -n default -- \
  wget -qO- -T 5 http://metrino-trino.metrino.svc:8080/v1/info
```

The request should time out. If it prints JSON, the cluster is not enforcing `NetworkPolicy`, and anyone who
can run a pod can query Trino as any user. Do not load real data until this is fixed.

## Notes

- **Cost.** The NAT gateway and the load balancer bill every hour, even when nothing uses them. See
  [Cost](../cost).
- **Spot nodes** cost much less, but Trino's coordinator should not run on them.
- **Kubernetes versions.** EKS charges extra for versions past standard support, so keep `kubernetes_version`
  current.
- **Managed database.** The chart runs PostgreSQL inside the cluster. For backups and failover, consider
  Amazon RDS and point Metabase at it with chart values. The Helm chart documentation lists the PostgreSQL
  settings.
- **TLS at the load balancer.** If you prefer AWS Certificate Manager, replace Traefik with the AWS Load Balancer
  Controller and put its annotations in `ingress.annotations` and `web.ingressAnnotations`.

## Taking it down

```bash
terraform destroy
```

This deletes the database. If the destroy stalls on the VPC, a load balancer is probably still attached. Delete
Traefik's service with `kubectl delete svc traefik -n traefik`, then run the destroy again.
