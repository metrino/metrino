output "ingress_address" {
  description = "Point the DNS records for metabase_host and web_host here (a CNAME for a hostname, an A record for an IP address)."
  value = try(
    data.kubernetes_service.traefik.status[0].load_balancer[0].ingress[0].hostname,
    data.kubernetes_service.traefik.status[0].load_balancer[0].ingress[0].ip,
    "pending: run `kubectl get svc -n traefik` in a minute",
  )
}

output "namespace" {
  value = kubernetes_namespace.metrino.metadata[0].name
}

output "next_steps" {
  value = <<-EOT
    1. Create DNS records for ${var.metabase_host} and ${var.web_host} pointing at the ingress_address.
    2. Wait for the pods:  kubectl get pods -n ${var.namespace}
    3. Run scripts/bootstrap-metabase.sh to create the first administrator, the API key and the Trino connection.
    4. Set up Google sign-in in Metabase (Admin > Settings > Authentication) and create the web site's OAuth client.
    See docs/cloud/ for the full steps.
  EOT
}
