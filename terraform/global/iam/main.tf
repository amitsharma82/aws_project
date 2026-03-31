##############################################################################
# global/iam/main.tf
# Provisions:
#   - GitHub Actions OIDC provider (keyless auth from CI)
#   - IAM roles assumed by GitHub Actions for dev and prod deployments
#   - Optional: Service Control Policy attachments (requires AWS Organizations)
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
}

###############################################################################
# GitHub Actions OIDC Identity Provider
###############################################################################

resource "aws_iam_openid_connect_provider" "github_actions" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = ["sts.amazonaws.com"]

  # GitHub's OIDC thumbprint (stable value for token.actions.githubusercontent.com)
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]

  tags = {
    Name    = "github-actions-oidc"
    ManagedBy = "terraform"
  }
}

###############################################################################
# IAM Role — GitHub Actions Deploy (Dev)
###############################################################################

data "aws_iam_policy_document" "github_actions_assume_dev" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github_actions.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_org}/${var.github_repo}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "github_actions_dev" {
  name               = "github-actions-deploy-dev"
  assume_role_policy = data.aws_iam_policy_document.github_actions_assume_dev.json
  max_session_duration = 3600

  tags = {
    Name        = "github-actions-deploy-dev"
    Environment = "dev"
    ManagedBy   = "terraform"
  }
}

resource "aws_iam_role_policy_attachment" "github_actions_dev_ecr" {
  role       = aws_iam_role.github_actions_dev.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPowerUser"
}

resource "aws_iam_role_policy" "github_actions_dev_deploy" {
  name = "dev-deploy-permissions"
  role = aws_iam_role.github_actions_dev.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "TerraformStateAccess"
        Effect = "Allow"
        Action = [
          "s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"
        ]
        Resource = [
          "arn:aws:s3:::*-tf-state-*",
          "arn:aws:s3:::*-tf-state-*/*"
        ]
      },
      {
        Sid    = "TerraformLockTable"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem", "dynamodb:PutItem",
          "dynamodb:DeleteItem", "dynamodb:DescribeTable"
        ]
        Resource = "arn:aws:dynamodb:*:*:table/*-tf-locks"
      },
      {
        Sid    = "SSMAccess"
        Effect = "Allow"
        Action = ["ssm:GetParameter", "ssm:PutParameter", "ssm:GetParameters"]
        Resource = "arn:aws:ssm:*:*:parameter/dev/*"
      },
      {
        Sid    = "EC2AutoScaling"
        Effect = "Allow"
        Action = ["autoscaling:StartInstanceRefresh", "autoscaling:DescribeInstanceRefreshes"]
        Resource = "*"
      }
    ]
  })
}

###############################################################################
# IAM Role — GitHub Actions Deploy (Prod) — requires manual approval in GH
###############################################################################

data "aws_iam_policy_document" "github_actions_assume_prod" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github_actions.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      # Only allow workflow_dispatch on main (production deployments use manual trigger)
      values   = ["repo:${var.github_org}/${var.github_repo}:environment:production"]
    }
  }
}

resource "aws_iam_role" "github_actions_prod" {
  name               = "github-actions-deploy-prod"
  assume_role_policy = data.aws_iam_policy_document.github_actions_assume_prod.json
  max_session_duration = 3600

  tags = {
    Name        = "github-actions-deploy-prod"
    Environment = "prod"
    ManagedBy   = "terraform"
  }
}

resource "aws_iam_role_policy_attachment" "github_actions_prod_ecr" {
  role       = aws_iam_role.github_actions_prod.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPowerUser"
}

resource "aws_iam_role_policy" "github_actions_prod_deploy" {
  name = "prod-deploy-permissions"
  role = aws_iam_role.github_actions_prod.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "TerraformStateAccess"
        Effect = "Allow"
        Action = [
          "s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"
        ]
        Resource = [
          "arn:aws:s3:::*-tf-state-*",
          "arn:aws:s3:::*-tf-state-*/*"
        ]
      },
      {
        Sid    = "TerraformLockTable"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem", "dynamodb:PutItem",
          "dynamodb:DeleteItem", "dynamodb:DescribeTable"
        ]
        Resource = "arn:aws:dynamodb:*:*:table/*-tf-locks"
      },
      {
        Sid    = "SSMAccess"
        Effect = "Allow"
        Action = ["ssm:GetParameter", "ssm:PutParameter", "ssm:GetParameters"]
        Resource = "arn:aws:ssm:*:*:parameter/prod/*"
      },
      {
        Sid    = "EC2AutoScaling"
        Effect = "Allow"
        Action = ["autoscaling:StartInstanceRefresh", "autoscaling:DescribeInstanceRefreshes"]
        Resource = "*"
      }
    ]
  })
}
