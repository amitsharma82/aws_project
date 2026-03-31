output "alb_dns_name" {
  value = module.compute.alb_dns_name
}

output "ecr_repository_url" {
  value = module.compute.ecr_repository_url
}

output "prometheus_url" {
  value = module.monitoring.prometheus_url
}

output "grafana_url" {
  value = module.monitoring.grafana_url
}

output "db_secret_arn" {
  value = module.database.db_secret_arn
}

output "replica_endpoint" {
  description = "Read replica endpoint — promote this during DR failover"
  value       = module.database.replica_endpoint
  sensitive   = true
}
