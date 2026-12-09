output "ingress_address" {
  value = module.metrino.ingress_address
}

output "kubeconfig_command" {
  value = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}

output "next_steps" {
  value = module.metrino.next_steps
}
