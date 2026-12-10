# Everything that goes inside a cluster: an ingress controller with automatic HTTPS, the Secrets the chart needs,
# and the Metrino chart itself. The cluster comes from the cloud folder that calls this module.
#
# The community ingress-nginx controller was retired in March 2026, so this uses Traefik. The chart's Ingress
# objects have no TLS section, so Traefik gets the certificates itself (Let's Encrypt, HTTP-01) and the
# annotations below tell it to.

locals {
  # Annotations the chart copies onto its Ingress objects (ingress.annotations and web.ingressAnnotations).
  ingress_annotations = {
    "traefik.ingress.kubernetes.io/router.entrypoints"      = "websecure"
    "traefik.ingress.kubernetes.io/router.tls"              = "true"
    "traefik.ingress.kubernetes.io/router.tls.certresolver" = "letsencrypt"
  }

  create_oauth_secret = var.oauth_client_id != "" && var.oauth_client_secret != ""
}

resource "kubernetes_namespace" "metrino" {
  metadata {
    name = var.namespace
  }
}

# The reverse proxy, the group syncs and the web pod read the Metabase API key from this Secret, and none of
# them starts without it. The real key only exists once Metabase is running, so Terraform creates a placeholder
# and never touches it again. scripts/bootstrap-metabase.sh replaces it.
resource "kubernetes_secret" "metabase_api_key" {
  metadata {
    name      = "metabase-api-key"
    namespace = kubernetes_namespace.metrino.metadata[0].name
  }

  data = {
    "api-key" = "placeholder-replaced-by-bootstrap"
  }

  lifecycle {
    ignore_changes = [data]
  }
}

resource "random_password" "oauth_cookie" {
  count   = local.create_oauth_secret ? 1 : 0
  length  = 32
  special = false
}

resource "kubernetes_secret" "web_oauth2_proxy" {
  count = local.create_oauth_secret ? 1 : 0

  metadata {
    name      = "web-oauth2-proxy"
    namespace = kubernetes_namespace.metrino.metadata[0].name
  }

  data = {
    "client-id"     = var.oauth_client_id
    "client-secret" = var.oauth_client_secret
    "cookie-secret" = random_password.oauth_cookie[0].result
  }
}

resource "helm_release" "traefik" {
  name             = "traefik"
  namespace        = "traefik"
  create_namespace = true
  repository       = "https://traefik.github.io/charts"
  chart            = "traefik"
  version          = var.traefik_chart_version

  values = [yamlencode({
    # Let's Encrypt keeps its certificates on a volume, so a restart does not ask for them again.
    persistence = {
      enabled = true
      path    = "/data"
    }
    certificatesResolvers = {
      letsencrypt = {
        acme = {
          email = var.acme_email
          storage = "/data/acme.json"
          httpChallenge = {
            entryPoint = "web"
          }
        }
      }
    }
    # Send plain HTTP to HTTPS.
    additionalArguments = [
      "--entryPoints.web.http.redirections.entryPoint.to=websecure",
      "--entryPoints.web.http.redirections.entryPoint.scheme=https",
    ]
    # One replica: the certificate file is on one volume.
    deployment = {
      replicas = 1
    }
    # The chart's own Ingress objects are plain Kubernetes Ingress.
    providers = {
      kubernetesIngress = {
        enabled = true
      }
    }
  })]
}

# Where DNS must point. AWS gives a hostname, Google Cloud and Azure give an IP address.
data "kubernetes_service" "traefik" {
  metadata {
    name      = "traefik"
    namespace = "traefik"
  }

  depends_on = [helm_release.traefik]
}

resource "helm_release" "metrino" {
  name       = var.release_name
  namespace  = kubernetes_namespace.metrino.metadata[0].name
  repository = "oci://ghcr.io/metrino/metrino/charts"
  chart      = "metrino"
  version    = var.chart_version

  # Metabase and Trino take a while to start on a new cluster.
  timeout = 900

  values = [
    yamlencode({
      ingress = {
        enabled     = true
        host        = var.metabase_host
        annotations = local.ingress_annotations
      }
      web = {
        enabled            = true
        host               = var.web_host
        metabaseLinkUrl    = "https://${var.metabase_host}"
        ingressAnnotations = local.ingress_annotations
        emailDomains       = var.email_domains
      }
      # The access rules. The file's contents are passed as one string, so quotes and commas need no escaping.
      accessPolicy = {
        rules = file(var.rules_file)
      }
    }),
    yamlencode(var.extra_values),
  ]

  depends_on = [
    kubernetes_secret.metabase_api_key,
    helm_release.traefik,
  ]
}
