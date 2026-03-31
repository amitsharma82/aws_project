variable "project" { type = string }
variable "environment" { type = string }

variable "public_subnet_id" {
  description = "Public subnet ID where monitoring EC2 is placed"
  type        = string
}

variable "monitoring_sg_id" { type = string }
variable "monitoring_instance_profile_name" { type = string }

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "key_name" {
  description = "EC2 key pair name for SSH access (optional — SSM preferred)"
  type        = string
  default     = ""
}

variable "common_tags" {
  type    = map(string)
  default = {}
}
