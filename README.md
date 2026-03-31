# Enterprise AWS DevOps Infrastructure Blueprint

A complete, production-grade DevOps reference project demonstrating the full lifecycle: infrastructure provisioning, configuration management, containerised deployment, CI/CD, monitoring, logging, security, and disaster recovery — all on AWS.

## Architecture Overview

```
Internet
   │
   ▼
[ALB - Public Subnets]
   │
   ▼
[ASG App Servers - Private Subnets]  ←→  [Prometheus/Grafana EC2]
   │
   ▼
[RDS MySQL Multi-AZ - DB Subnets]
   │
   ▼
[AWS Backup + S3 Cross-Region Replication]
```

**Full architecture diagrams:** see [docs/architecture-diagram.md](docs/architecture-diagram.md)

## What's Included

| Layer | Technology |
|---|---|
| Infrastructure as Code | Terraform (modules + environments) |
| Configuration Management | Ansible (roles: common, app, prometheus, grafana) |
| Containerisation | Docker multi-stage + docker-compose (local dev) |
| Application | Flask (Python) with `/health` and `/metrics` endpoints |
| CI/CD | GitHub Actions (lint → test → scan → deploy) |
| Monitoring | Prometheus + Grafana |
| Logging | AWS CloudWatch Logs + metric alarms → SNS |
| Security | AWS GuardDuty, Security Hub, Config; Trivy + checkov in CI |
| Disaster Recovery | RDS read replica, AWS Backup, S3 cross-region replication |
| Secrets | AWS Secrets Manager (DB creds) + SSM Parameter Store (config) |

## Repository Structure

```
aws_project/
├── .github/workflows/       # CI/CD pipelines
├── ansible/                 # Configuration management
│   ├── inventory/           # Dynamic AWS EC2 inventory
│   ├── playbooks/           # Site, deploy, monitoring, backup
│   └── roles/               # common, app, prometheus, grafana
├── docker/                  # App container + local dev compose
├── docs/                    # Architecture, implementation guide, day-in-the-life
├── scripts/                 # Bootstrap and DR runbook scripts
└── terraform/
    ├── environments/        # dev/ and prod/ configurations
    ├── global/iam/          # GitHub OIDC, org-level IAM
    └── modules/             # networking, security, compute, database,
                             # monitoring, logging, backup
```

## Quick Start

### Prerequisites

- AWS CLI v2 configured with admin credentials
- Terraform >= 1.6
- Ansible >= 2.14
- Docker + docker-compose
- Python 3.11+

### 1. Bootstrap Terraform Backend

```bash
export AWS_REGION=us-east-1
export PROJECT_NAME=myproject
bash scripts/bootstrap.sh
```

This creates the S3 state bucket and DynamoDB lock table.

### 2. Provision Global IAM (GitHub OIDC)

```bash
cd terraform/global/iam
terraform init
terraform apply -var="github_org=YOUR_ORG" -var="github_repo=YOUR_REPO"
```

### 3. Deploy Dev Environment

```bash
cd terraform/environments/dev
cp terraform.tfvars.example terraform.tfvars   # edit values
terraform init
terraform plan
terraform apply
```

### 4. Configure Servers with Ansible

```bash
cd ansible
ansible-playbook -i inventory/aws_ec2.yml playbooks/site.yml \
  -e "app_version=latest ecr_repo=123456789.dkr.ecr.us-east-1.amazonaws.com/myapp"
```

### 5. Run Locally with Docker

```bash
cd docker
docker-compose up
# App: http://localhost:5000/health
# Metrics: http://localhost:5000/metrics
```

## CI/CD Flow

```
PR opened
  └─► ci.yml: lint + test + Trivy scan + checkov IaC scan

Merge to main
  └─► deploy-dev.yml: build → push ECR → terraform apply dev → ansible deploy

Manual approval
  └─► deploy-prod.yml: plan → human approves → apply prod → ansible deploy
```

## Day-to-Day DevOps Tasks

See [docs/day-in-the-life.md](docs/day-in-the-life.md) for a realistic walkthrough of:
- Morning infrastructure health checks
- Deploying a new application version
- Investigating and resolving alerts
- Rotating secrets
- Testing disaster recovery
- Updating Terraform configurations

## Implementation Guide

See [docs/implementation-guide.md](docs/implementation-guide.md) for the full step-by-step setup guide across 8 phases.

## Security Posture

- No long-lived AWS credentials in CI (OIDC assumed roles)
- No secrets in code (Secrets Manager + SSM)
- Container image scanning on every build (Trivy)
- IaC security scanning on every PR (checkov)
- OS hardening via Ansible common role (fail2ban, auditd, SSH hardening)
- AWS GuardDuty + Security Hub enabled via Terraform

## Disaster Recovery

- **RTO target:** ~15 minutes (read replica promotion)
- **RPO target:** ~5 minutes (automated RDS backups every 5 min transaction logs)
- DR runbook: `scripts/dr-failover.sh`
- Full DR documentation: [docs/implementation-guide.md#disaster-recovery](docs/implementation-guide.md#phase-8-disaster-recovery)
