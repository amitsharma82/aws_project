##############################################################################
# modules/logging/main.tf
#
# Creates:
#   - CloudWatch Log Groups (application, nginx/ALB, system)
#   - Log metric filters for error rates and HTTP 5xx
#   - CloudWatch Alarms triggered by metric filters
#   - SNS topic + email subscription for alert routing
##############################################################################

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

###############################################################################
# CloudWatch Log Groups
###############################################################################

resource "aws_cloudwatch_log_group" "application" {
  name              = "/app/${var.environment}/application"
  retention_in_days = var.log_retention_days

  tags = merge(var.common_tags, {
    Name = "${var.project}-${var.environment}-app-logs"
  })
}

resource "aws_cloudwatch_log_group" "nginx" {
  name              = "/app/${var.environment}/nginx"
  retention_in_days = var.log_retention_days

  tags = var.common_tags
}

resource "aws_cloudwatch_log_group" "system" {
  name              = "/app/${var.environment}/system"
  retention_in_days = var.log_retention_days

  tags = var.common_tags
}

###############################################################################
# SNS Topic for Alerts
###############################################################################

resource "aws_sns_topic" "alerts" {
  name = "${var.project}-${var.environment}-alerts"

  tags = merge(var.common_tags, {
    Name = "${var.project}-${var.environment}-alerts"
  })
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email != "" ? 1 : 0
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# Store SNS ARN in SSM for use by other modules and the DR script
resource "aws_ssm_parameter" "sns_alerts_arn" {
  name  = "/${var.environment}/sns/alerts-topic-arn"
  type  = "String"
  value = aws_sns_topic.alerts.arn

  tags = var.common_tags
}

###############################################################################
# Metric Filters — Application Error Rate
###############################################################################

resource "aws_cloudwatch_log_metric_filter" "app_errors" {
  name           = "${var.project}-${var.environment}-app-errors"
  log_group_name = aws_cloudwatch_log_group.application.name
  pattern        = "[timestamp, level=ERROR, ...]"

  metric_transformation {
    name          = "AppErrorCount"
    namespace     = "${var.project}/${var.environment}"
    value         = "1"
    default_value = "0"
    unit          = "Count"
  }
}

resource "aws_cloudwatch_metric_alarm" "app_error_rate" {
  alarm_name          = "${var.project}-${var.environment}-high-error-rate"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "AppErrorCount"
  namespace           = "${var.project}/${var.environment}"
  period              = 300
  statistic           = "Sum"
  threshold           = var.error_count_threshold
  alarm_description   = "Application error rate exceeded ${var.error_count_threshold} errors in 5 minutes"
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

###############################################################################
# Metric Filters — ALB 5xx Rate (sourced from ALB access logs via subscription)
###############################################################################

resource "aws_cloudwatch_log_metric_filter" "alb_5xx" {
  name           = "${var.project}-${var.environment}-alb-5xx"
  log_group_name = aws_cloudwatch_log_group.nginx.name
  pattern        = "[..., status_code=5*, ...]"

  metric_transformation {
    name          = "ALB5xxCount"
    namespace     = "${var.project}/${var.environment}"
    value         = "1"
    default_value = "0"
    unit          = "Count"
  }
}

resource "aws_cloudwatch_metric_alarm" "alb_5xx_rate" {
  alarm_name          = "${var.project}-${var.environment}-alb-5xx-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "ALB5xxCount"
  namespace           = "${var.project}/${var.environment}"
  period              = 60
  statistic           = "Sum"
  threshold           = 10
  alarm_description   = "More than 10 HTTP 5xx responses in the last minute"
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alerts.arn]
}

###############################################################################
# ALB Native Metrics Alarm
###############################################################################

resource "aws_cloudwatch_metric_alarm" "alb_target_response_time" {
  alarm_name          = "${var.project}-${var.environment}-alb-high-latency"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "TargetResponseTime"
  namespace           = "AWS/ApplicationELB"
  period              = 60
  extended_statistic  = "p95"
  threshold           = 2
  alarm_description   = "p95 response time exceeds 2 seconds"
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = var.alb_arn_suffix
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
}
