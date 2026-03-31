variable "project" {
  description = "Project name (used as resource prefix)"
  type        = string
  default     = "awsdevops"
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "dr_region" {
  description = "DR region for cross-region backup replication"
  type        = string
  default     = "us-west-2"
}

variable "owner" {
  description = "Team or person responsible for this environment"
  type        = string
  default     = "platform-team"
}

variable "allowed_cidrs" {
  description = "CIDRs allowed to access bastion and monitoring UIs (your office/VPN IP)"
  type        = list(string)
  default     = ["0.0.0.0/0"]  # CHANGE THIS in production!
}

variable "alert_email" {
  description = "Email to receive CloudWatch alarm notifications"
  type        = string
  default     = ""
}

variable "key_pair_name" {
  description = "EC2 key pair for SSH access (optional — SSM Session Manager preferred)"
  type        = string
  default     = ""
}
