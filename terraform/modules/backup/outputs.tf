output "backup_vault_arn" {
  value = aws_backup_vault.main.arn
}

output "backup_plan_id" {
  value = aws_backup_plan.main.id
}

output "primary_data_bucket" {
  value = aws_s3_bucket.primary.id
}

output "dr_replica_bucket" {
  value = aws_s3_bucket.dr_replica.id
}
