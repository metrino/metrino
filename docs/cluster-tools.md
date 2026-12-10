---
outline: [2, 3]
---

# Working with Your Cluster

Metrino runs on a [Kubernetes cluster](https://kubernetes.io/docs/concepts/architecture/), a group of machines (called nodes) that run apps in containers. This page covers how to get a cluster, how to connect to it from your computer, and the tools you can use to look at what's running on it, like checking whether Metrino's pods have started or reading their logs.

This is an opinionated guide. It describes the tools we've found work well, but there are plenty of other ways and tools to work with a cluster. If your organization already has its own, feel free to use those instead.

## Getting a cluster

If your IT team runs a cluster, ask them for access to a namespace (a separate area of the cluster) for Metrino, and for a kubeconfig file to connect with. They'll probably already have their own tools for looking at what's running on it, such as [Rancher](https://www.rancher.com/), which you can ask about too.

If you're creating a cluster yourself, each cloud provider has a guide:

- [Amazon Elastic Kubernetes Service (EKS)](https://docs.aws.amazon.com/eks/latest/userguide/getting-started.html)
- [Google Kubernetes Engine (GKE)](https://docs.cloud.google.com/kubernetes-engine/docs/how-to/creating-a-zonal-cluster)
- [Azure Kubernetes Service (AKS)](https://learn.microsoft.com/en-us/azure/aks/learn/quick-kubernetes-deploy-portal)

### What Metrino needs

Whichever way you get a cluster, Metrino needs a few things from it:

- **An ingress controller,** which is the part of the cluster that sends visitors to the right app based on the web address they used. Metrino needs one so people can reach Metabase (and the [web panel](./web-panel.md)) from their browsers. Each cloud provider has its own, and the [Kubernetes docs](https://kubernetes.io/docs/concepts/services-networking/ingress-controllers/) list others.
- **HTTPS and DNS.** Your web addresses need to point at the ingress controller, and they need to work with `https://`. Metrino doesn't make HTTPS certificates itself, so this depends on how your ingress controller is set up.
- **Enough memory.** Trino can use up to 8 GB of memory, so at least one of your nodes needs more than that. A node with 16 GB of memory is a good place to start.

One thing to watch out for: some kinds of clusters give each container a small amount of memory unless it asks for more, which is too little for Trino. [GKE Autopilot](https://docs.cloud.google.com/kubernetes-engine/docs/concepts/autopilot-resource-requests) gives each container 2 GB, and [EKS on Fargate](https://docs.aws.amazon.com/eks/latest/userguide/fargate-pod-configuration.html) gives each one 0.5 GB. So for now, choose a cluster where you pick the nodes yourself, like a GKE Standard cluster or EKS with managed node groups. Google's quickstart for creating a cluster makes an Autopilot cluster, which is why the GKE link above goes to the Standard cluster guide.

## Connecting to your cluster

You will need [`kubectl`](https://kubernetes.io/docs/tasks/tools/) and [`helm`](https://helm.sh/docs/intro/install/) on your computer, along with a [kubeconfig](https://kubernetes.io/docs/concepts/configuration/organize-cluster-access-kubeconfig/) file, which tells them which cluster to connect to and how to sign in. Each cloud provider has a command-line tool that writes the kubeconfig for you:

| Provider | Command-line tool | Getting a kubeconfig |
|---|---|---|
| AWS (EKS) | [`aws`](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) | [`aws eks update-kubeconfig`](https://docs.aws.amazon.com/eks/latest/userguide/create-kubeconfig.html) |
| Google Cloud (GKE) | [`gcloud`](https://docs.cloud.google.com/sdk/docs/install) | [`gcloud container clusters get-credentials`](https://docs.cloud.google.com/kubernetes-engine/docs/how-to/cluster-access-for-kubectl) |
| Azure (AKS) | [`az`](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli) | [`az aks get-credentials`](https://learn.microsoft.com/en-us/azure/aks/learn/quick-kubernetes-deploy-cli#connect-to-the-cluster) |

If your IT team runs the cluster, they'll give you the kubeconfig file instead. To check that it works, run:

```bash
kubectl version
```

If it lists a "Server Version", you're connected.

## Looking inside your cluster

Once Metrino is running, you'll sometimes want to look at what's happening inside the cluster: whether its pods have started, why one keeps restarting, or what its logs say. A pod is one running copy of an app, made of one or more containers, and each container keeps a log of what it's doing. Any of the tools below can show you these.

### Your cloud provider's console

If your cluster is on a cloud provider, its website (called the console) can show you what's running without installing anything:

- **GKE:** open **Kubernetes Engine** > **Workloads**, choose a deployment, and open its **Logs** tab. GKE saves logs in [Cloud Logging](https://docs.cloud.google.com/kubernetes-engine/docs/concepts/about-logs) by default, so you can look back at older ones too ([Google's guide](https://docs.cloud.google.com/kubernetes-engine/docs/how-to/view-logs)).
- **AKS:** open your cluster, go to **Kubernetes resources** > **Workloads**, choose a pod, and click **Live logs** ([Microsoft's guide](https://learn.microsoft.com/en-us/azure/azure-monitor/containers/container-insights-livedata-overview)). This shows the logs as they happen. To look back at older logs, you'll need to turn on Container Insights.
- **EKS:** the EKS console can [list your cluster's pods](https://docs.aws.amazon.com/eks/latest/userguide/view-kubernetes-resources.html), but it can't show their logs. To read logs in the AWS console, you'll need to install the [Amazon CloudWatch Observability add-on](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/install-CloudWatch-Observability-EKS-addon.html), which sends them to CloudWatch.

### Headlamp

[Headlamp](https://headlamp.dev/) is a free desktop app from the Kubernetes project that shows everything in your cluster, including each container's logs. It uses the same kubeconfig file as `kubectl`, so it works with any cluster you can connect to, including one your IT team runs. You can [download it](https://headlamp.dev/docs/latest/installation/desktop/) for Windows, macOS or Linux.

### k9s

[k9s](https://k9scli.io/) shows your cluster in your terminal, and lets you move between pods, read their logs and restart them with a few keys. It's handy if you're already using a terminal for `kubectl`. Its site has [install instructions](https://k9scli.io/topics/install/).

### kubectl

You can do everything with `kubectl` alone, which is why the rest of these docs always give the `kubectl` command too. These are the commands they use, where `<namespace>` is the namespace you installed Metrino in:

| Command | What it does |
|---|---|
| `kubectl get pods -n <namespace>` | Lists Metrino's pods, and whether each one is `Running`. |
| `kubectl describe pod <pod-name> -n <namespace>` | Explains why a pod isn't starting, at the bottom under "Events". |
| `kubectl logs deploy/<deployment> -c <container> -n <namespace>` | Shows one container's logs. Add `-f` to keep watching new lines. |
| `kubectl rollout restart deployment/<deployment> -n <namespace>` | Restarts an app, for example so it reads a Secret you changed. |

The [`kubectl` quick reference](https://kubernetes.io/docs/reference/kubectl/quick-reference/) lists many more.
