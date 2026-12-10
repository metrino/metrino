variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "name" {
  description = "Name used for the VPC and the cluster."
  type        = string
  default     = "metrino"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version. Use one still in standard support; older versions cost more."
  type        = string
  default     = "1.33"
}

variable "node_instance_type" {
  description = "Node size. Trino's default heap is 8 GB, so use at least 16 GB of memory per node."
  type        = string
  default     = "m7i.xlarge"
}

variable "node_count" {
  description = "Number of nodes."
  type        = number
  default     = 2
}

variable "api_allowed_cidrs" {
  description = "Addresses allowed to reach the cluster's API. Replace the default with your own."
  type        = list(string)
  default     = ["0.0.0.0/0"]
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
  description = "Extra chart values, such as your Trino catalogs."
  type        = any
  default     = {}
}
