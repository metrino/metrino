output "ingress_address" {
  value = module.metrino.ingress_address
}

output "kubeconfig_command" {
  value = "gcloud container clusters get-credentials ${google_container_cluster.this.name} --zone ${var.zone} --project ${var.project_id}"
}

output "next_steps" {
  value = module.metrino.next_steps
}
