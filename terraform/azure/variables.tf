variable "subscription_id" {
  description = "The Azure subscription to create everything in."
  type        = string
}

variable "location" {
  type    = string
  default = "eastus"
}

variable "name" {
  type    = string
  default = "metrino"
}

variable "sku_tier" {
  description = "Free or Standard. Standard adds an uptime SLA and a per-cluster fee."
  type        = string
  default     = "Free"
}

variable "vm_size" {
  description = "Node size. Trino's default heap is 8 GB, so use at least 16 GB of memory per node."
  type        = string
  default     = "Standard_D4s_v5"
}

variable "node_count" {
  type    = number
  default = 2
}

variable "api_allowed_cidrs" {
  description = "Addresses allowed to reach the cluster's API. Empty allows everyone, which is not recommended."
  type        = list(string)
  default     = []
}

variable "metabase_host" {
  type = string
}

variable "web_host" {
  type = string
}

variable "acme_email" {
  type = string
}

variable "rules_file" {
  type = string
}

variable "chart_version" {
  type    = string
  default = "0.1.0"
}

variable "email_domains" {
  type    = list(string)
  default = ["*"]
}

variable "oauth_client_id" {
  type    = string
  default = ""
}

variable "oauth_client_secret" {
  type      = string
  default   = ""
  sensitive = true
}

variable "extra_values" {
  type    = any
  default = {}
}
