output "sns_topic_arn" {
  value = aws_sns_topic.alerts.arn
}

output "app_log_group_name" {
  value = aws_cloudwatch_log_group.application.name
}

output "system_log_group_name" {
  value = aws_cloudwatch_log_group.system.name
}
