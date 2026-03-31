variable "project" { type = string }
variable "environment" { type = string }

variable "log_retention_days" {
  type    = number
  default = 30
}

variable "alert_email" {
  description = "Email address to receive CloudWatch alarm notifications"
  type        = string
  default     = ""
}

variable "error_count_threshold" {
  description = "Number of errors in a 5-minute window that triggers the alarm"
  type        = number
  default     = 50
}

variable "alb_arn_suffix" {
  description = "ALB ARN suffix for native metric alarms (format: app/name/abc123)"
  type        = string
  default     = ""
}

variable "common_tags" {
  type    = map(string)
  default = {}
}
