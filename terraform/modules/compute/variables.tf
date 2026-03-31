variable "project" { type = string }
variable "environment" { type = string }
variable "aws_region" { type = string }

variable "vpc_id" { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "private_subnet_ids" { type = list(string) }

variable "alb_sg_id" { type = string }
variable "app_sg_id" { type = string }

variable "app_instance_profile_name" { type = string }

variable "app_port" {
  type    = number
  default = 5000
}

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "asg_min_size" {
  type    = number
  default = 1
}

variable "asg_max_size" {
  type    = number
  default = 4
}

variable "asg_desired_capacity" {
  type    = number
  default = 2
}

variable "certificate_arn" {
  description = "ACM certificate ARN for HTTPS listener (leave empty for HTTP only in dev)"
  type        = string
  default     = ""
}

variable "common_tags" {
  type    = map(string)
  default = {}
}
