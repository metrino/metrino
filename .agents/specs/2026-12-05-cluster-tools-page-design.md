# Docs: a "Working with Your Cluster" page

## Why

The deployment docs keep needing to say "look at the logs" or "check the pods", and the only way they show is
`kubectl`. Many readers will have a cloud console in front of them already, and some would rather use a graphical
tool. Explaining those tools at each spot would repeat itself, so they get one page, which the other pages link
to. The same page is the natural home for getting a cluster in the first place.

## Decisions (the user's)

1. **A new page** documenting the tools for setting up and using a cluster on the different cloud platforms, and
   the tools for inspecting a running cluster: the cloud providers' consoles, Headlamp, `kubectl` and k9s.
2. **Other pages link to it where needed,** such as when they tell you to look at the logs.
3. **They always still give the `kubectl` command,** in case the reader hasn't set up or used a graphical tool.
4. **Creating a cluster is covered by linking** to each provider's guide.
5. **Say in some places that these are opinionated guides:** there are plenty of other methods, tools and
   resources for working with a cluster.
6. **The `trino-coordinator` naming notes are removed** (done; uncommitted).

## Design

### The page (`docs/cluster-tools.md`, sidebar "Working with Your Cluster", under Deployment after Web Panel)

1. **Intro,** with the opinionated-guide note: this is one way to do it, with tools we've found work well; there
   are many others, and if your organization already has its own, use those.
2. **Getting a cluster.** One link per provider to its "create a cluster" guide (EKS, GKE, AKS), and "if your IT
   team runs the cluster, ask them for access to a namespace". Then what Metrino needs from any cluster:
   - an ingress controller, with HTTPS for your web addresses, and DNS you can point at it;
   - memory: Trino's coordinator is set to use up to 8 GB, so at least one node needs 16 GB or more (my call,
     from the chart's `-Xmx8G`; the builder states it as a rough guide);
   - a caution about cluster types that give each container a small default size when the chart doesn't set
     one (GKE Autopilot, EKS on Fargate), since Trino doesn't fit. The builder verifies this against each
     provider's docs, and leaves it out if it can't be confirmed.
3. **Connecting to it.** Each provider's command-line tool (`aws`, `gcloud`, `az`) and how it writes a
   kubeconfig; `kubectl` and `helm`. The provider links now in the Overview's "Getting a Kubeconfig" move here.
4. **Looking inside a running cluster:**
   - **Your cloud provider's console:** GKE (Workloads > a deployment > Logs tab; logs kept in Cloud Logging);
     AKS (Kubernetes resources > Workloads > a pod > Live logs, live only unless Container Insights is on);
     EKS (the console lists pods but doesn't show logs; logs need CloudWatch Container Insights, which the
     builder verifies).
   - **Headlamp:** a free desktop app from the Kubernetes project that opens any cluster with your kubeconfig.
   - **k9s:** a full-screen terminal view of the cluster.
   - **`kubectl`:** the commands the docs use: `get pods`, `logs` (with `-c` for one container), `describe`,
     `rollout restart`, each with a line on what it's for.
   Each tool gets a link to its own docs. No step-by-step guides for any of them.

### Other pages

- **Overview:** "Getting a Kubeconfig" keeps its heading (the template links to its anchor) and becomes two
  sentences: what a kubeconfig is, the `kubectl version` check, and a link to the new page. The page's intro (or
  the deploy template section) gets one sentence that this is one opinionated way to deploy.
- **Links to the new page,** next to the `kubectl` command that stays: the Metabase page's "Check that it works"
  logs, the Overview's `kubectl get pods` checks (template step 6, Install the chart), and the web panel's
  restart.

## Non-goals

- Step-by-step guides to any provider's console or tool.
- Recommending one cloud provider.
- Rancher, which a reader only has if their IT team runs it. (My call: a mention in the "ask your IT team"
  line is enough.)

## Left to the builder

- The exact links, checked to return 200.
- Verifying the Autopilot/Fargate caution, the EKS logs requirement, and that Headlamp shows pod logs.
- Wording, in the user's voice; the user sees it before anything is committed.

## Done when

The site builds, every link returns 200, the template's anchors still exist, and the user approves the wording.
