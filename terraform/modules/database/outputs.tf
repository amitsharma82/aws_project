output "db_endpoint" {
  description = "Primary RDS instance endpoint"
  value       = aws_db_instance.primary.address
}

output "db_port" {
  value = aws_db_instance.primary.port
}

output "db_name" {
  value = aws_db_instance.primary.db_name
}

output "replica_endpoint" {
  description = "Read replica endpoint (used as DR target)"
  value       = aws_db_instance.replica.address
}

output "db_secret_arn" {
  description = "ARN of Secrets Manager secret containing DB credentials"
  value       = aws_secretsmanager_secret.db_password.arn
}

output "db_instance_id" {
  value = aws_db_instance.primary.id
}
