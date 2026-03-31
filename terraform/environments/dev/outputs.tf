output "alb_dns_name" {
  description = "Application Load Balancer DNS — use this to access the app"
  value       = module.compute.alb_dns_name
}

output "ecr_repository_url" {
  description = "ECR URL — push images here for deployment"
  value       = module.compute.ecr_repository_url
}

output "prometheus_url" {
  value = module.monitoring.prometheus_url
}

output "grafana_url" {
  value = module.monitoring.grafana_url
}

output "db_endpoint" {
  value     = module.database.db_endpoint
  sensitive = true
}

output "db_secret_arn" {
  description = "Secrets Manager ARN containing DB credentials"
  value       = module.database.db_secret_arn
}

output "vpc_id" {
  value = module.networking.vpc_id
}
