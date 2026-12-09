variable "project_id" {
  description = "The Google Cloud project to create everything in."
  type        = string
}

variable "region" {
  type    = string
  default = "us-central1"
}

variable "zone" {
  description = "A zone in the region. One zone means no spare capacity if the zone fails."
  type        = string
  default     = "us-central1-a"
}

variable "name" {
  type    = string
  default = "metrino"
}

variable "machine_type" {
  description = "Node size. Trino's default heap is 8 GB, so use at least 16 GB of memory per node."
  type        = string
  default     = "e2-standard-4"
}

variable "node_count" {
  type    = number
  default = 2
}

variable "deletion_protection" {
  description = "Set to false before running terraform destroy."
  type        = bool
  default     = true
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
