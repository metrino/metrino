output "ingress_address" {
  value = module.metrino.ingress_address
}

output "kubeconfig_command" {
  value = "az aks get-credentials --resource-group ${azurerm_resource_group.this.name} --name ${azurerm_kubernetes_cluster.this.name}"
}

output "next_steps" {
  value = module.metrino.next_steps
}
