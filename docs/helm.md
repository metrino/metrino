# Helm Chart Options

## Metabase

The following settings configure how Metabase is deployed. User administration, connecting to individual Trino catalogs, and other parts of Metabase's administration happen on Metabase's admin pages.

 * `deployName`: The name of the Metabase service. String, default: `metabase-deployment` 
 * `image`: The version of Metabase used. String, default: `metabase/metabase:v0.64.x`
 * `reverseProxyPort`: The port the reverse proxy that sits between Metabase and Trino listens on. Integer, default: `9090`
 * `apiKeySecret.name`: If you change this, also change the `metabase-api-key` volume in `trino.coordinator.additionalVolumes` to match, since the Trino chart's values can't refer to this one. String, default: `metabase-api-key`
   
    The reverse proxy (a sidecar in the Metabase pod) uses a Metabase API key to look up which user ran each query, and the Metabase sync (a sidecar in the Trino coordinator pod) uses it to read users and groups. The web panel's pod (when `web.enabled` is true) runs its own Metabase sync with it too. Each reads the key from a file mounted from the `metabase-api-key` Secret. The Secret is optional, so the pods start without it, but until it exists queries through the proxy fail and nobody is in any group.

    Once Metabase is up, create the key in Metabase under Admin > Settings > Authentication > API keys, in the Administrators group, then create the Secret:

    ```
    kubectl create secret generic metabase-api-key -n metrino \
      --from-literal=api-key=<metabase-api-key>
    ```

    The pods pick up the key within about a minute, and a rotated one the same way, without a restart. See [Rotating the API key](./metabase-setup.md#rotating-the-api-key).
 * `apiKeySecret.key` String, default: `api-key`
 * `replicas`: The number of Metabase pods that are running. Integer, default: `1`

 * `database.deployName`: String, default: `metabase-database-deployment`
    
    Metabase uses a [separate application database](https://www.metabase.com/learn/metabase-basics/administration/administration-and-operation/metabase-in-production). These settings show Metabase how to connect to it. By default, it is a postgres database.

 * `database.serviceName`: String, default: `metabase-database`
 * `database.selectorLabel`: String, default: `metabase-database`
 * `database.name`: String, default: `metabase-database`
 * `database.type`: String, default: `postgres`
 * `database.port`: String, default: `5432`

## Ingress

 * `enabled`: Whether Metabase is exposed at all. Boolean, default: `false`
 * `host`: The hostname Metabase is served on. String, default: `""`
 * `annotations`: Any additional annotations the ingress controller needs. Object, default `{}`

## Web

The web site that serves documentation for all users, as well as admin pages and Prometheus (if enabled) for administrators. 

 * `enabled`: Whether the site is served. Boolean, default: `false`
 * `host`: The hostname the site is served on. This must be set when `enabled` is `true`. String, default: `""` 
 * `ingressAnnotations`: Any additional annotations the ingress controller needs. Object, default `{}`
 * `metabaseLinkUrl`: The base URL used to link to Metabase pages from the web site. It should be of the form `https://<ingress.host>`. String, default: `""`
 * `image.registry`: String, default `ghcr.io`
    
    The image values control where the container the web server uses is found.
 * `image.repository`: String, default `metrino/metrino-web`
 * `image.tag`: If left empty, this defaults to the chart's appVersion. String, default `""`
 * `imagePullSecrets`: List, default: `[]`

    The location of the secrets needed to pull the container. It will likely be of the form
    ```
    imagePullSecrets:
      - name: ghcr-pull
    ```
  * `oauth2Proxy.image`: The image used for the oauth2 proxy that ensures only users with access Metabase can access the documentation, and only users with admin permissions in Metabase can access the admin pages. String, default: `quay.io/oauth2-proxy/oauth2-proxy:v7.15.5`
  * `oauth2Proxy.secretName`: The Secret with keys client-id and client-secret (the Google OAuth client) and cookie-secret. The secret must be created by hand in Kubernetes. String, default: `web-oauth2-proxy`
 * `emailDomains`: This controls what domains the oauth2 proxy allows to sign in. Regardless of its value, only accounts that can sign in to Metabase may sign in to the web server. List, default `['*']` (all google accounts may access)

## PostgreSQL

For full documentation of this subchart, see [Bitnami's docs for their PostgreSQL chart](https://github.com/bitnami/charts/blob/main/bitnami/postgresql/README.md). The only settings listed here are ones that were adjusted by metrino.

 * `auth.username`: String, default: `metabase`
 * `auth.database`: String, default: `metabase-database`

## Trino

For additional documentation on Trino helm chart values, read [their official helm docs](https://github.com/trinodb/charts/blob/main/charts/trino/README.md).

 * `identityImage.registry`: String, default: `ghcr.io`
   
    The identityImage values control where the metabase-sync container, which is used to sync user groups between Metabase and Trino, is found.
 * `identityImage.repository`: String, default: `metrino/metrino-identity`
 * `identityImage.tag`: String, default: `""`
 * `directAccess.enabled`: Whether people can sign in to Trino directly with Google, in Trino's web UI, the Trino CLI or other SQL tools, at Trino's own web address. When enabled, the chart adds an ingress for Trino, a NetworkPolicy that lets anything reach Trino's HTTPS port (8443), and Google sign-in alongside passwords. Trino won't start until the `trino-oauth2-secret` Secret exists, and `server.workers` must be `0`. See [Direct Access to Trino](./direct-access.md). Boolean, default: `false`
 * `directAccess.host`: The hostname Trino is served on. This must be set when `directAccess.enabled` is `true`. String, default: `""`
 * `directAccess.ingressAnnotations`: Any additional annotations the ingress controller needs. These must make it connect to Trino over HTTPS, without checking Trino's self-signed certificate. For ingress-nginx, that's `nginx.ingress.kubernetes.io/backend-protocol: HTTPS`. Object, default `{}`
 * `additionalConfigProperties`: Any Trino [config property](https://trino.io/docs/current/admin/properties.html) can be set here. The Trino chart runs each entry through Helm's `tpl` and leaves out the ones that come out empty. List, default: `[http-server.process-forwarded=true, internal-communication.shared-secret=${ENV:INTERNAL_SHARED_SECRET}]`, plus the Google sign-in settings, which only appear when `directAccess.enabled` is `true`.

    Password authentication requires a secret that Trino's nodes share, read here from the `INTERNAL_SHARED_SECRET` environment variable (see `envFrom`). As this value is a list, a values file that sets `additionalConfigProperties` must copy the direct access entries from metrino/values.yaml.
 * `envFrom`: Environment variables for Trino's pods. By default, `INTERNAL_SHARED_SECRET` from the `trino-internal-secret` Secret, which must be created before the first deploy (see the README), and `CLIENT_ID` and `CLIENT_SECRET` from the `trino-oauth2-secret` Secret, which is only needed when `directAccess.enabled` is `true`. List, default:
    ```
    - secretRef:
        name: trino-internal-secret
    - secretRef:
        name: trino-oauth2-secret
        optional: true
    ```
 * `server.config.authenticationType`: How clients sign in to Trino. Every client must send a password. When `directAccess.enabled` is `true`, an entry in `additionalConfigProperties` changes this to `PASSWORD,OAUTH2`, so people can sign in with Google too. String, default: `PASSWORD`
 * `server.config.https.enabled`: Serves HTTPS on the coordinator, which Trino requires for passwords. Plain HTTP stays on for Trino's own pods. Boolean, default: `true`
 * `server.config.https.port`: Integer, default: `8443`
 * `server.config.https.keystore.path`: Trino's key and certificate, from `coordinator.secretMounts`. String, default: `/etc/trino/tls/trino.pem`
 * `auth.passwordAuthSecret`: The Secret with Trino's password file (key `password.db`, bcrypt hashes), which Trino mounts, and the plain passwords of its two accounts: `metabase` (key `metabase`, used by the Metabase pod's reverse proxy) and `prometheus` (key `prometheus`, used by Prometheus). It must be created before the first deploy (see the README). String, default: `trino-password`
 * `networkPolicy.enabled`: If enabled, only connections that match the [NetworkPolicy](https://kubernetes.io/docs/concepts/services-networking/network-policies/) in `networkPolicy.ingress will be allowed to connect to Trino. The default policy allows only Trino pods, Metabase, and Prometheus to connect, and Metabase and Prometheus only over HTTPS (8443), since they send passwords. When `directAccess.enabled` is `true`, the chart adds its own NetworkPolicy that lets anything reach 8443. Boolean, default: `true`
 * `networkPolicy.ingress`: The network policy that is enforced on incoming traffic. List, default:

    ```yaml
    - from:
        - podSelector:
            matchLabels:
              # The Metabase pod (metabase-deployment.yaml). Written out because the Trino chart can't
              # template this list.
              app.kubernetes.io/name: metrino
              app.kubernetes.io/component: metabase
      ports:
        - protocol: TCP
          port: 8443
    - from:
        - podSelector:
            matchLabels:
              # The Prometheus server pod. Written out because the Trino chart can't template this list.
              app.kubernetes.io/component: server
              app.kubernetes.io/name: prometheus

      ports:
        - protocol: TCP
          port: 8443
    ```

  * `opa.enabled`: If true, enables the [Open Policy Agent](https://www.openpolicyagent.org/) sidecar used for access control. Boolean, default: `true`
  * `opa.policyConfigMap`: The name of the ConfigMap containing OPA's rules. The ConfigMap is created automatically by this chart unless `accessPolicy.create` is `false`, which it is not by default. String, default: `trino-opa-policies`
  * `server.coordinatorExtraConfig`: Lines added to the coordinator's `config.properties`. By default, it turns on two system access controls, file-based rules and OPA (both in `coordinator.additionalConfigFiles`), and Trino allows an operation only if both do. This can't go in the Trino chart's `accessControl` value, which writes `access-control.properties`: that file holds a single access control. String, default:

    ```
    access-control.config-files=/etc/trino/file-access-control.properties,/etc/trino/opa.properties
    ```
  
 * `initContainer.coordinator`: A list of [InitContainers](https://kubernetes.io/docs/concepts/workloads/pods/init-containers/) for Trino. By default, it runs metabase-sync, which creates Trino's group file from Metabase's data. As this value is a list, a values file that sets `initContainers.coordinator` must copy the metabase-sync list item from metrino/values.yanl.   
 * `server.workers`:  Integer, default: `0`

   The number of workers run alongside the coordinator. The current default is for a low-volume enviroment, and likely should be increased if significant traffic is expected. Additionally, `coordinator.config.nodeScheduler.includeCoordinator` should be set to false if there is a large number of workers. This must stay `0` while `directAccess.enabled` is `true`, since workers can't take the Google sign-in settings.
 * `coordinator.config.nodeScheduler.includeCoordinator`: Boolean, default: `true`
 * `coordinator.secretMounts`: Secrets mounted on the coordinator. By default, the `trino-tls` Secret at `/etc/trino/tls`: a self-signed certificate for HTTPS, as `trino.pem` (key and certificate, which Trino serves) and `trino.crt` (the certificate alone, which the reverse proxy and Prometheus trust). It must be created before the first deploy (see the README). List, default:
    ```
    - name: trino-tls
      secretName: trino-tls
      path: /etc/trino/tls
    ```
 * `coordinator.additionalVolumes`: Volumes added to the coordinator. List, default:
    ```
    - name: trino-groups
      emptyDir: {}
    - name: metabase-api-key
      secret:
        secretName: metabase-api-key
        optional: true
    ```
 * `coordinator.additionalVolumeMounts`: Volume mounts added to the coordinator. List, default:
    ```
    - name: trino-groups
      mountPath: /etc/trino-groups
      readOnly: true
    ```
 * `coordinator.additionalConfigFiles`: Files written to the coordinator's `/etc/trino`, keyed by file name. Object, default:
    * `group-provider.properties`: Trino's groups, read from the group file the Metabase sync writes.
    * `file-access-control.properties` and `access-rules.json`: [file-based access control](https://trino.io/docs/current/security/file-system-access-control.html), a backstop to OPA. Nothing can be written to any catalog, only the `prometheus` user reads system information such as `/metrics`, and only `metabase`, the account the reverse proxy signs in as, may run queries as another user (never as `prometheus`).
    * `opa.properties`: Points Trino at the OPA sidecar, including the endpoint for asking about all of a query's column masks in one request, which the Trino chart has no setting for.

## Accesspolicy
 * `create`: If true, the chart automatically creates a ConfigMap containing Trino's access rules from the file specified by `accessPolicy.rules`. Otherwise, the ConfigMap must be created manually and `trino.opa.policyConfigMap` must be set to the name of the manually created ConfigMap. Boolean, default: `true`
 * `rules`: The rego rules that determine what portions of the data a user querried for they are allowed to access. If left empty, only administrators can access data. This value is typically set via `--set-file accessPolicy.rules=<file>` in a helm command. String, default: `""`

## Prometheus

For additional documentation, see the [Prometheus helm chart's documentaiton](https://github.com/prometheus-community/helm-charts/blob/main/charts/prometheus/README.md).

 * `enabled`: Whether Prometheus is run at all. Boolean, default: `false`
 * `server.baseURL`: String, default: `/prometheus`
    
    Administrators access Prometheus via the web site, which serves it under /prometheus. As this URL is passed on unchanged, Prometheus must be told that it is served via /prmetheus. These values should not be adjusted unless the corresponding location on the web site is also adjusted.
 * `server.prefixURL`: String, default: `/prometheus`
 * `rbac`: Boolean, default: `false`

   `rbac` controls whether rolls are created by prometheus automatically, or whether they must be created manually. At its current default of false, the [ClusterRole](https://kubernetes.io/docs/reference/access-authn-authz/rbac/) must be created manually in order for prometheus to function.
 * `prometheus-node-exporter.enabled`: Whether to collect hardware and OS metrics from the cluster. Boolean, default: `false`
 * `kube-state-metrics.enabled`: Whether to collect metrics on Kubernetes objects. Boolean, default: `false` 
 * `scrapeConfigs`: The default scraping configuration of Prometheus for Kubernetes. By default, most of the scraping types have been disabled in favor of manual setup in `extraScrapeConfigs`. Object.
 * `server.extraSecretMounts`: Mounts the `prometheus` account's password from the `trino-password` Secret, which Prometheus signs in to Trino with. List.
 * `server.extraVolumes` and `server.extraVolumeMounts`: Mount Trino's certificate, only `trino.crt` from the `trino-tls` Secret, so Prometheus can check it when scraping Trino over HTTPS. List.
 * `extraScrapeConfigs`: Additional scraping configuration that is added to Prometheus' config file. The default scrapes Metabase, and Trino over HTTPS as the `prometheus` user. String. 

## SampleConnectors

These sample connectors can be used for testing. Currently, a jbdc connecto and an http connector are offered.

 * `enabled`: Whether the sample connectors are run. Boolean, default: `false`
 * `image.registry`: String, default `ghcr.io`
    
    The image values control where the containers for the sample containers are found.
 * `image.jdbcRepository`: String, default `metrino/metrino-example-jdbc`
 * `image.httpRepository`: String, default `metrino/metrino-example-http`
 * `image.tag`: If left empty, this defaults to the chart's appVersion. String, default `""`
 * `imagePullSecrets`: List, default: `[]`

    The location of the secrets needed to pull the container. It will likely be of the form
    ```
    imagePullSecrets:
      - name: ghcr-pull
    ```
