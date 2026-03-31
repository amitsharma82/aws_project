##############################################################################
# modules/backup/main.tf
#
# Creates:
#   - AWS Backup vault
#   - Backup plan with daily, weekly, and monthly rules
#   - Backup selection covering RDS instances tagged for backup
#   - S3 bucket for cross-region replication (DR)
##############################################################################

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    aws.dr = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

###############################################################################
# AWS Backup Vault
###############################################################################

resource "aws_backup_vault" "main" {
  name        = "${var.project}-${var.environment}-backup-vault"
  kms_key_arn = var.kms_key_arn

  tags = merge(var.common_tags, {
    Name = "${var.project}-${var.environment}-backup-vault"
  })
}

###############################################################################
# Backup Plan
###############################################################################

resource "aws_backup_plan" "main" {
  name = "${var.project}-${var.environment}-backup-plan"

  # Daily backup — retained for 14 days
  rule {
    rule_name         = "daily-backup"
    target_vault_name = aws_backup_vault.main.name
    schedule          = "cron(0 2 * * ? *)"  # 02:00 UTC daily

    lifecycle {
      delete_after = 14
    }

    copy_action {
      destination_vault_arn = aws_backup_vault.dr.arn

      lifecycle {
        delete_after = 14
      }
    }
  }

  # Weekly backup — retained for 35 days
  rule {
    rule_name         = "weekly-backup"
    target_vault_name = aws_backup_vault.main.name
    schedule          = "cron(0 3 ? * SUN *)"  # Sunday 03:00 UTC

    lifecycle {
      delete_after = 35
    }
  }

  # Monthly backup — retained for 365 days
  rule {
    rule_name         = "monthly-backup"
    target_vault_name = aws_backup_vault.main.name
    schedule          = "cron(0 4 1 * ? *)"  # 1st of month 04:00 UTC

    lifecycle {
      cold_storage_after = 30   # Move to cold storage after 30 days
      delete_after       = 365
    }
  }

  tags = var.common_tags
}

###############################################################################
# DR Backup Vault (in DR region)
###############################################################################

resource "aws_backup_vault" "dr" {
  provider = aws.dr
  name     = "${var.project}-${var.environment}-backup-vault-dr"

  tags = merge(var.common_tags, {
    Name = "${var.project}-${var.environment}-backup-vault-dr"
  })
}

###############################################################################
# Backup Selection — targets resources by tag
###############################################################################

resource "aws_iam_role" "backup" {
  name = "${var.project}-${var.environment}-backup-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "backup.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.common_tags
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "backup_restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

resource "aws_backup_selection" "rds" {
  name         = "${var.project}-${var.environment}-rds-backup"
  plan_id      = aws_backup_plan.main.id
  iam_role_arn = aws_iam_role.backup.arn

  # Select all resources with the tag Backup=true in this environment
  selection_tag {
    type  = "STRINGEQUALS"
    key   = "Backup"
    value = "true"
  }

  selection_tag {
    type  = "STRINGEQUALS"
    key   = "Environment"
    value = var.environment
  }
}

###############################################################################
# S3 Bucket for Cross-Region Replication (application data / exports)
###############################################################################

resource "aws_s3_bucket" "primary" {
  bucket        = "${var.project}-${var.environment}-data-${var.account_id}"
  force_destroy = var.environment != "prod"

  tags = merge(var.common_tags, {
    Name   = "${var.project}-${var.environment}-data"
    Backup = "true"
  })
}

resource "aws_s3_bucket_versioning" "primary" {
  bucket = aws_s3_bucket.primary.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket" "dr_replica" {
  provider      = aws.dr
  bucket        = "${var.project}-${var.environment}-data-dr-${var.account_id}"
  force_destroy = var.environment != "prod"

  tags = merge(var.common_tags, {
    Name = "${var.project}-${var.environment}-data-dr"
  })
}

resource "aws_s3_bucket_versioning" "dr_replica" {
  provider = aws.dr
  bucket   = aws_s3_bucket.dr_replica.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_iam_role" "s3_replication" {
  name = "${var.project}-${var.environment}-s3-replication-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "s3.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.common_tags
}

resource "aws_iam_role_policy" "s3_replication" {
  name = "s3-replication-policy"
  role = aws_iam_role.s3_replication.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetReplicationConfiguration", "s3:ListBucket"]
        Resource = aws_s3_bucket.primary.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObjectVersionForReplication", "s3:GetObjectVersionAcl", "s3:GetObjectVersionTagging"]
        Resource = "${aws_s3_bucket.primary.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:ReplicateObject", "s3:ReplicateDelete", "s3:ReplicateTags"]
        Resource = "${aws_s3_bucket.dr_replica.arn}/*"
      }
    ]
  })
}

resource "aws_s3_bucket_replication_configuration" "main" {
  depends_on = [aws_s3_bucket_versioning.primary]
  bucket     = aws_s3_bucket.primary.id
  role       = aws_iam_role.s3_replication.arn

  rule {
    id     = "replicate-all"
    status = "Enabled"

    destination {
      bucket        = aws_s3_bucket.dr_replica.arn
      storage_class = "STANDARD_IA"
    }
  }
}
