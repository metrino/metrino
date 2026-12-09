# What it costs to run

This page gives a planning estimate for running Metrino on AWS, Google Cloud or Azure. It tells you whether a
pilot costs hundreds or thousands of dollars a month. It does not replace each cloud's own pricing calculator.

## What the system is made of

| Part | Runs as | Notes |
|---|---|---|
| Metabase | One pod running a JVM | The dashboards. It needs a lot of memory and is mostly idle between queries |
| Trino coordinator | One pod running a JVM | The chart defaults to an 8 GB heap with no container limit, so this pod decides the node size |
| Trino workers | None by default | The coordinator also does the workers' job. Add workers only when queries outgrow one machine |
| PostgreSQL | One pod and a disk | Metabase's own database |
| Reverse proxy, group syncs and OPA | Small sidecar containers | A few tens of megabytes each |
| Web site | One pod with four small containers | Documentation and admin pages |
| Prometheus | Optional | Off by default |
| Ingress controller | One small pod and a load balancer | |

## Sizing profiles

These profiles are starting points, not promises.

| Profile | Suited to | Nodes |
|---|---|---|
| **Small** | A pilot or a single school, up to about 10 people | 2 nodes, each with 4 vCPU and 16 GB |
| **Medium** | A district with dozens of people and several data sources | 3 nodes, each with 8 vCPU and 32 GB |
| **Large** | Many people, heavy queries and added workers | 5 nodes, each with 16 vCPU and 64 GB |

The Medium and Large node prices below assume that the price doubles and quadruples with the size. That is
roughly true within one machine family, but real prices vary a little.

## Prices used

Hourly, on demand, Linux, US regions, in US dollars:

| Item | AWS (us-east-1) | Google Cloud (us-central1) | Azure (East US) |
|---|---|---|---|
| Node with 4 vCPU and 16 GB | $0.2016 (`m7i.xlarge`) | $0.134 (`e2-standard-4`) | $0.192 (`D4s v5`) |
| Managed Kubernetes control plane | $0.10 | $0.10, offset by a $74.40 monthly credit for one zonal cluster | $0 on the Free tier, $0.10 on the Standard tier |
| Load balancer | About $0.0225 plus usage (an Application Load Balancer; a network load balancer is in the same range) | Not priced | Not priced |

Cheaper purchase options exist. AWS lists a spot price of around $0.075 for the node above, and a one-year
reservation at about $91 a month instead of $147. Do not run Trino's coordinator on spot nodes.

## Monthly estimate

These figures cover nodes and the control plane for a 730-hour month. **Add the costs listed under "Not
priced" below.**

| Profile | AWS | Google Cloud | Azure |
|---|---|---|---|
| **Small**: nodes | $294 | $196 | $280 |
| Control plane | $73 | $0 with the zonal credit, otherwise $73 | $0 on Free, $73 on Standard |
| **Small total** | **about $367** | **about $196 to $269** | **about $280 to $353** |
| **Medium**: nodes | $883 | $587 | $841 |
| Control plane | $73 | $0 or $73 | $0 or $73 |
| **Medium total** | **about $956** | **about $587 to $660** | **about $841 to $914** |
| **Large**: nodes | $2,943 | $1,956 | $2,803 |
| Control plane | $73 | $0 or $73 | $0 or $73 |
| **Large total** | **about $3,016** | **about $1,956 to $2,029** | **about $2,803 to $2,876** |

The Google Cloud credit covers one zonal cluster per billing account, so it applies only if this is your only
such cluster. Add a load balancer to each total, at roughly $16 to $20 a month before usage charges.

### Not priced

| Cost | Why it matters |
|---|---|
| NAT gateway (AWS) | The Terraform creates one so that private nodes can reach the internet. It bills by the hour and by the data it carries. Check the current rate |
| Disks | Metabase's database is small, and node disks default to 50 GB each. Expect a few dollars a month |
| Data transfer out | Dashboards are light, but large exports or a data source in another region add up |
| Backups | The chart does not back up PostgreSQL. Snapshots or a managed database cost extra and are worth having |
| Managed PostgreSQL | Optional, but recommended once the data is real |
| DNS and certificates | A few cents a month. Let's Encrypt certificates are free |
| Your data sources | A database or API that Trino reads from may have its own cost |
| Support plans | On some clouds, paid support is a percentage of what you spend |
| People's time | For most small deployments this is the largest cost: patching, upgrades and access requests |

### What the totals show

- A small but sensible setup costs a few hundred dollars a month on any of the three clouds. On these numbers
  Google Cloud is cheapest, mainly because of its lower node price and its free credit.
- Memory decides the node size, not CPU. Trino's default heap is 8 GB. For a small data set you can reduce it with
  a chart value and use smaller nodes. Test that before you rely on it.
- Nodes make up most of the total, about three quarters for a Small AWS setup and more for larger ones. The
  control plane is a fixed charge.
- A one-year reservation or a savings plan can cut the node cost by about a third. It is worth buying once the
  deployment is stable.

## Cost of the AI features

The Metabase MCP server adds no cost to the deployment. It runs inside Metabase, and Metabase includes it in every plan. Each person pays for their own AI client and subscription, or your organization pays for them. Check the provider's current pricing, and see [AI and LLM](./ai/) for what to review before people connect.

## Measure it

Do this on a real deployment before you set a budget.

1. Deploy the Small profile with your real data sources.
2. After a week of ordinary use, see what the pods and nodes actually used:

```bash
kubectl top pods -n metrino
kubectl top nodes
```

3. Look at the peak, not the average. Trino's memory spikes when a large query runs.
4. If the nodes are much emptier than the table assumed, try smaller nodes or fewer of them. If pods restart
   because they ran out of memory, move up a size.
5. Add `resources` requests and limits for Trino to the chart values. Kubernetes can then schedule it properly,
   and the estimate stays accurate.

## Sources

The prices were read in December 2026. Open each page for the current figure. Pages marked "third party" are
price trackers, not the provider.

- [Amazon EKS pricing](https://aws.amazon.com/eks/pricing/)
- [AWS Elastic Load Balancing pricing](https://aws.amazon.com/elasticloadbalancing/pricing/)
- [AWS EBS pricing](https://aws.amazon.com/ebs/pricing)
- [m7i.xlarge price, DoiT](https://www.doit.com/compute/spot/us-east-1/m7i.xlarge) (third party)
- [Google Kubernetes Engine pricing](https://cloud.google.com/kubernetes-engine/pricing)
- [e2-standard-4 price, gcloud-compute.com](https://gcloud-compute.com/e2-standard-4.html) (third party)
- [Azure Kubernetes Service pricing](https://azure.microsoft.com/pricing/details/kubernetes-service/)
- [AKS pricing tiers](https://learn.microsoft.com/azure/aks/free-standard-pricing-tiers)
- [D4s v5 price, azurespeed.com](https://www.azurespeed.com/AzureVmPricing/Standard_D4s_v5) (third party)
