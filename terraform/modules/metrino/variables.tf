variable "namespace" {
  description = "Kubernetes namespace for Metrino."
  type        = string
  default     = "metrino"
}

variable "release_name" {
  description = "Helm release name. The setup script and the docs assume \"metrino\"."
  type        = string
  default     = "metrino"
}

variable "chart_version" {
  description = "Version of the published Metrino chart (oci://ghcr.io/metrino/metrino/charts/metrino)."
  type        = string
  default     = "0.1.0"
}

variable "metabase_host" {
  description = "Hostname Metabase is served on, e.g. metabase.example.org. Its DNS record must point at the load balancer (see the ingress_address output)."
  type        = string
}

variable "web_host" {
  description = "Hostname for the docs and admin site, e.g. metrino-web.example.org."
  type        = string
}

variable "acme_email" {
  description = "Contact address for Let's Encrypt certificates."
  type        = string
}

variable "rules_file" {
  description = "Path to your access rules file (Rego, package trino, defining `rules`). opa/rules.rego in the repository is the sample."
  type        = string
}

variable "email_domains" {
  description = "Google account domains allowed to sign in to the web site. [\"*\"] allows any account; the site still shows nothing to anyone without a Metabase group."
  type        = list(string)
  default     = ["*"]
}

variable "oauth_client_id" {
  description = "Google OAuth client ID for the web site's sign-in. Leave empty to create the Secret by hand."
  type        = string
  default     = ""
}

variable "oauth_client_secret" {
  description = "Google OAuth client secret. Ends up in Terraform state, so keep the state encrypted and private."
  type        = string
  default     = ""
  sensitive   = true
}

variable "extra_values" {
  description = "Extra chart values, merged over the module's. Use this for catalogs, for example."
  type        = any
  default     = {}
}

variable "traefik_chart_version" {
  description = "Exact version of the Traefik Helm chart used as the ingress controller. Null installs the newest, which is not repeatable: after the first apply, look up the version that was installed (helm list -n traefik) and pin it here."
  type        = string
  default     = null
}
