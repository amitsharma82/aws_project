##############################################################################
# environments/prod/main.tf
#
# Production environment — HA-focused:
#   - 3 NAT gateways (one per AZ)
#   - m5.large EC2 instances
#   - db.r6g.large RDS Multi-AZ
#   - Deletion protection enabled
#   - Longer backup retention
##############################################################################

terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

provider "aws" {
  alias  = "dr"
  region = var.dr_region
}

data "aws_caller_identity" "current" {}

locals {
  project     = var.project
  environment = "prod"

  common_tags = {
    Project     = local.project
    Environment = local.environment
    ManagedBy   = "terraform"
    Owner       = var.owner
    CostCenter  = var.cost_center
  }
}

###############################################################################
# Networking — 3 NAT gateways for AZ-level resilience
###############################################################################

module "networking" {
  source = "../../modules/networking"

  project     = local.project
  environment = local.environment

  vpc_cidr           = "10.1.0.0/16"
  availability_zones = ["${var.aws_region}a", "${var.aws_region}b", "${var.aws_region}c"]

  public_subnet_cidrs   = ["10.1.0.0/24", "10.1.1.0/24", "10.1.2.0/24"]
  private_subnet_cidrs  = ["10.1.10.0/24", "10.1.11.0/24", "10.1.12.0/24"]
  database_subnet_cidrs = ["10.1.20.0/24", "10.1.21.0/24", "10.1.22.0/24"]

  nat_gateway_count = 3  # One per AZ for full HA

  common_tags = local.common_tags
}

###############################################################################
# Security
###############################################################################

module "security" {
  source = "../../modules/security"

  project     = local.project
  environment = local.environment
  aws_region  = var.aws_region

  vpc_id   = module.networking.vpc_id
  app_port = 5000

  bastion_allowed_cidrs    = var.allowed_cidrs
  monitoring_allowed_cidrs = var.allowed_cidrs

  common_tags = local.common_tags
}

###############################################################################
# Logging
###############################################################################

module "logging" {
  source = "../../modules/logging"

  project     = local.project
  environment = local.environment

  log_retention_days    = 90
  alert_email           = var.alert_email
  error_count_threshold = 25  # Tighter threshold in prod

  alb_arn_suffix = module.compute.alb_arn != "" ? split(":", module.compute.alb_arn)[5] : ""

  common_tags = local.common_tags
}

###############################################################################
# Compute — larger instances, more replicas
###############################################################################

module "compute" {
  source = "../../modules/compute"

  project     = local.project
  environment = local.environment
  aws_region  = var.aws_region

  vpc_id             = module.networking.vpc_id
  public_subnet_ids  = module.networking.public_subnet_ids
  private_subnet_ids = module.networking.private_subnet_ids

  alb_sg_id = module.security.alb_sg_id
  app_sg_id = module.security.app_sg_id

  app_instance_profile_name = module.security.app_instance_profile_name

  instance_type        = "m5.large"
  asg_min_size         = 2
  asg_max_size         = 10
  asg_desired_capacity = 3

  certificate_arn = var.acm_certificate_arn

  common_tags = local.common_tags
}

###############################################################################
# Database — Multi-AZ, larger instance
###############################################################################

module "database" {
  source = "../../modules/database"

  project     = local.project
  environment = local.environment

  database_subnet_ids = module.networking.database_subnet_ids
  rds_sg_id           = module.security.rds_sg_id
  kms_key_arn         = module.security.rds_kms_key_arn

  db_instance_class         = "db.r6g.large"
  db_replica_instance_class = "db.r6g.large"
  db_allocated_storage      = 100
  db_max_allocated_storage  = 500
  multi_az                  = true
  backup_retention_days     = 35

  sns_topic_arn = module.logging.sns_topic_arn

  common_tags = local.common_tags
}

###############################################################################
# Monitoring
###############################################################################

module "monitoring" {
  source = "../../modules/monitoring"

  project     = local.project
  environment = local.environment

  public_subnet_id                 = module.networking.public_subnet_ids[0]
  monitoring_sg_id                 = module.security.monitoring_sg_id
  monitoring_instance_profile_name = module.security.monitoring_instance_profile_name

  instance_type = "t3.medium"
  key_name      = var.key_pair_name

  common_tags = local.common_tags
}

###############################################################################
# Backup
###############################################################################

module "backup" {
  source = "../../modules/backup"

  providers = {
    aws    = aws
    aws.dr = aws.dr
  }

  project     = local.project
  environment = local.environment
  account_id  = data.aws_caller_identity.current.account_id
  kms_key_arn = module.security.rds_kms_key_arn

  common_tags = local.common_tags
}

###############################################################################
# SSM Parameters
###############################################################################

resource "aws_ssm_parameter" "db_endpoint" {
  name  = "/${local.environment}/db/endpoint"
  type  = "String"
  value = module.database.db_endpoint
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "alb_target_group_arn" {
  name  = "/${local.environment}/alb/target-group-arn"
  type  = "String"
  value = module.compute.target_group_arn
  tags  = local.common_tags
}
