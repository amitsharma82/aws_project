variable "project" { type = string }
variable "environment" { type = string }
variable "account_id" { type = string }

variable "kms_key_arn" {
  description = "KMS key ARN for backup vault encryption"
  type        = string
}

variable "common_tags" {
  type    = map(string)
  default = {}
}
