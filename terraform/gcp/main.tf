# Metrino on Google Cloud: a zonal GKE Standard cluster with one node pool, and the Metrino module on top.
# A zonal cluster is covered by GKE's monthly free credit for one cluster; a regional one is not.
# Not tested against a real project. Check the provider versions before use.

provider "google" {
  project = var.project_id
  region  = var.region
}

resource "google_project_service" "container" {
  project            = var.project_id
  service            = "container.googleapis.com"
  disable_on_destroy = false
}

resource "google_container_cluster" "this" {
  name     = var.name
  location = var.zone # a zone, not a region, makes this a zonal cluster

  # The default node pool is replaced by the one below.
  remove_default_node_pool = true
  initial_node_count       = 1

  deletion_protection = var.deletion_protection

  # Dataplane V2 enforces NetworkPolicy objects. Metrino relies on them to keep other pods away from Trino, which
  # believes any user name it is sent.
  datapath_provider = "ADVANCED_DATAPATH"

  dynamic "master_authorized_networks_config" {
    for_each = length(var.api_allowed_cidrs) > 0 ? [1] : []
    content {
      dynamic "cidr_blocks" {
        for_each = var.api_allowed_cidrs
        content {
          cidr_block = cidr_blocks.value
        }
      }
    }
  }

  depends_on = [google_project_service.container]
}

resource "google_container_node_pool" "default" {
  name       = "default"
  cluster    = google_container_cluster.this.name
  location   = var.zone
  node_count = var.node_count

  node_config {
    machine_type = var.machine_type
    disk_size_gb = 50
    oauth_scopes = ["https://www.googleapis.com/auth/cloud-platform"]
  }
}

data "google_client_config" "this" {}

provider "kubernetes" {
  host                   = "https://${google_container_cluster.this.endpoint}"
  cluster_ca_certificate = base64decode(google_container_cluster.this.master_auth[0].cluster_ca_certificate)
  token                  = data.google_client_config.this.access_token
}

provider "helm" {
  kubernetes {
    host                   = "https://${google_container_cluster.this.endpoint}"
    cluster_ca_certificate = base64decode(google_container_cluster.this.master_auth[0].cluster_ca_certificate)
    token                  = data.google_client_config.this.access_token
  }
}

module "metrino" {
  source = "../modules/metrino"

  metabase_host       = var.metabase_host
  web_host            = var.web_host
  acme_email          = var.acme_email
  rules_file          = var.rules_file
  chart_version       = var.chart_version
  email_domains       = var.email_domains
  oauth_client_id     = var.oauth_client_id
  oauth_client_secret = var.oauth_client_secret
  extra_values        = var.extra_values

  depends_on = [google_container_node_pool.default]
}
