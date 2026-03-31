output "alb_sg_id" {
  value = aws_security_group.alb.id
}

output "app_sg_id" {
  value = aws_security_group.app.id
}

output "rds_sg_id" {
  value = aws_security_group.rds.id
}

output "bastion_sg_id" {
  value = aws_security_group.bastion.id
}

output "monitoring_sg_id" {
  value = aws_security_group.monitoring.id
}

output "rds_kms_key_arn" {
  value = aws_kms_key.rds.arn
}

output "app_instance_profile_name" {
  value = aws_iam_instance_profile.app.name
}

output "monitoring_instance_profile_name" {
  value = aws_iam_instance_profile.monitoring.name
}
