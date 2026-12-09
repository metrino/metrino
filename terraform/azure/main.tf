# Metrino on Azure: a resource group, an AKS cluster with one node pool, and the Metrino module on top.
# Not tested against a real subscription. Check the provider versions before use.

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

resource "azurerm_resource_group" "this" {
  name     = "${var.name}-rg"
  location = var.location
}

resource "azurerm_kubernetes_cluster" "this" {
  name                = var.name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  dns_prefix          = var.name

  # "Free" has no uptime guarantee and no per-cluster fee. "Standard" adds a financially backed SLA for a fee.
  sku_tier = var.sku_tier

  default_node_pool {
    name       = "default"
    vm_size    = var.vm_size
    node_count = var.node_count
  }

  identity {
    type = "SystemAssigned"
  }

  # A network policy engine makes the cluster enforce NetworkPolicy objects. Metrino relies on them to keep other
  # pods away from Trino, which believes any user name it is sent.
  network_profile {
    network_plugin = "azure"
    network_policy = "azure"
  }

  dynamic "api_server_access_profile" {
    for_each = length(var.api_allowed_cidrs) > 0 ? [1] : []
    content {
      authorized_ip_ranges = var.api_allowed_cidrs
    }
  }
}

provider "kubernetes" {
  host                   = azurerm_kubernetes_cluster.this.kube_config[0].host
  client_certificate     = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].client_certificate)
  client_key             = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].client_key)
  cluster_ca_certificate = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].cluster_ca_certificate)
}

provider "helm" {
  kubernetes {
    host                   = azurerm_kubernetes_cluster.this.kube_config[0].host
    client_certificate     = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].client_certificate)
    client_key             = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].client_key)
    cluster_ca_certificate = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].cluster_ca_certificate)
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

  depends_on = [azurerm_kubernetes_cluster.this]
}
