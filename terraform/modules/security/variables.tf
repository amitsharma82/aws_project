variable "project" {
  type = string
}

variable "environment" {
  type = string
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "vpc_id" {
  description = "VPC ID from the networking module"
  type        = string
}

variable "app_port" {
  description = "Port the application container listens on"
  type        = number
  default     = 5000
}

variable "bastion_allowed_cidrs" {
  description = "CIDRs allowed SSH access to the bastion host (e.g. your office IP)"
  type        = list(string)
  default     = []
}

variable "monitoring_allowed_cidrs" {
  description = "CIDRs allowed access to Prometheus (9090) and Grafana (3000)"
  type        = list(string)
  default     = []
}

variable "common_tags" {
  type    = map(string)
  default = {}
}
