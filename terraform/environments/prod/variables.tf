variable "project" {
  type    = string
  default = "awsdevops"
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "dr_region" {
  type    = string
  default = "us-west-2"
}

variable "owner" {
  type    = string
  default = "platform-team"
}

variable "cost_center" {
  type    = string
  default = "engineering"
}

variable "allowed_cidrs" {
  description = "Restrict bastion/monitoring access to trusted CIDRs"
  type        = list(string)
}

variable "alert_email" {
  type = string
}

variable "key_pair_name" {
  type    = string
  default = ""
}

variable "acm_certificate_arn" {
  description = "ACM certificate for HTTPS on the ALB"
  type        = string
  default     = ""
}
