# Implementation Guide

Step-by-step guide to building this infrastructure from scratch.
Estimated time: 2–4 hours for the first complete setup.

---

## Prerequisites

Before starting, ensure you have:

| Tool | Version | Install |
|---|---|---|
| AWS CLI | v2.x | `https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html` |
| Terraform | >= 1.6 | `https://developer.hashicorp.com/terraform/install` |
| Ansible | >= 2.14 | `pip install ansible` |
| Docker | >= 24.x | `https://docs.docker.com/get-docker/` |
| Python | >= 3.11 | `https://python.org` |
| jq | any | `apt/brew install jq` |

AWS account prerequisites:
- Admin IAM credentials (`aws configure`)
- A GitHub account and this repo forked/cloned

---

## Phase 1: Bootstrap (Day 1, ~30 min)

### 1.1 Configure AWS CLI

```bash
aws configure
# AWS Access Key ID: <your-key>
# AWS Secret Access Key: <your-secret>
# Default region: us-east-1
# Default output: json

# Verify
aws sts get-caller-identity
```

### 1.2 Create Terraform Backend

The S3 bucket and DynamoDB table must exist before any `terraform init`.

```bash
export AWS_REGION=us-east-1
export PROJECT_NAME=awsdevops
bash scripts/bootstrap.sh
```

Note the output — it shows the exact backend config to use.

### 1.3 Update Backend Configuration

Edit `terraform/environments/dev/backend.tf` and fill in the bucket/table names:

```hcl
terraform {
  backend "s3" {
    bucket         = "awsdevops-tf-state-123456789012"
    key            = "dev/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "awsdevops-tf-locks"
    encrypt        = true
  }
}
```

Do the same for `terraform/environments/prod/backend.tf` (change key to `prod/...`).

---

## Phase 2: Global IAM (Day 1, ~20 min)

This sets up the GitHub Actions OIDC provider so CI/CD can assume AWS roles without static credentials.

```bash
cd terraform/global/iam
terraform init
terraform apply \
  -var="github_org=YOUR_GITHUB_ORG" \
  -var="github_repo=YOUR_REPO_NAME"
```

Note the output:
```
github_actions_dev_role_arn  = "arn:aws:iam::123456789012:role/github-actions-deploy-dev"
github_actions_prod_role_arn = "arn:aws:iam::123456789012:role/github-actions-deploy-prod"
```

Add these as GitHub repository secrets:
- `DEV_AWS_ROLE_ARN`
- `PROD_AWS_ROLE_ARN`

Also add:
- `ECR_REPO_NAME` = `awsdevops-dev-app`
- `ALERT_EMAIL` = your email

---

## Phase 3: Dev Environment Infrastructure (Day 1, ~45 min)

```bash
cd terraform/environments/dev
terraform init

# Review what will be created
terraform plan

# Apply (~15 min — RDS takes longest)
terraform apply
```

This creates:
- VPC + 9 subnets + 1 NAT gateway
- ALB, ASG (1 instance), ECR repo
- RDS MySQL (db.t3.micro, no multi-AZ for cost)
- Monitoring EC2 (t3.small)
- CloudWatch log groups + SNS alerts
- AWS Backup vault + plan
- GuardDuty + Security Hub enabled

```bash
# Verify outputs
terraform output
# alb_dns_name    = "awsdevops-dev-alb-abc123.us-east-1.elb.amazonaws.com"
# grafana_url     = "http://1.2.3.4:3000"
# prometheus_url  = "http://1.2.3.4:9090"
```

---

## Phase 4: Configure Servers with Ansible (Day 1, ~30 min)

### 4.1 Install Ansible dependencies

```bash
pip install ansible boto3 botocore
ansible-galaxy collection install amazon.aws community.aws community.docker
```

### 4.2 Test dynamic inventory

```bash
cd ansible
ansible-inventory -i inventory/aws_ec2.yml --list
# Should show groups: role_app, role_monitoring
```

### 4.3 Run the full site playbook

```bash
# First, get the ECR URL from Terraform output
ECR_REPO=$(cd ../terraform/environments/dev && terraform output -raw ecr_repository_url)

ansible-playbook -i inventory/aws_ec2.yml playbooks/site.yml \
  -e "environment=dev ecr_repo=$ECR_REPO app_version=latest aws_region=us-east-1"
```

This applies:
- **common** role — OS hardening, fail2ban, auditd, sysctl
- **app** role — Docker, ECR login, app container as systemd service
- **prometheus** role — binary install, EC2 service discovery config
- **grafana** role — OSS install, Prometheus datasource

---

## Phase 5: Build and Push the Application (Day 1, ~15 min)

### 5.1 Local testing first

```bash
cd docker
docker-compose up
# App: http://localhost:5000/health
# Grafana: http://localhost:3000 (admin/admin)
```

### 5.2 Build and push to ECR

```bash
# Login to ECR
aws ecr get-login-password --region us-east-1 | \
  docker login --username AWS --password-stdin $ECR_REPO

# Build and push
docker build -t $ECR_REPO:v1.0.0 docker/app/
docker push $ECR_REPO:v1.0.0

# Deploy via Ansible
cd ansible
ansible-playbook -i inventory/aws_ec2.yml playbooks/deploy-app.yml \
  -e "ecr_repo=$ECR_REPO app_version=v1.0.0 environment=dev"
```

### 5.3 Verify the deployment

```bash
ALB_URL=$(cd terraform/environments/dev && terraform output -raw alb_dns_name)
curl "http://$ALB_URL/health"
# {"status": "healthy", ...}

curl "http://$ALB_URL/api/items"
# {"items": [...], "count": 2}
```

---

## Phase 6: CI/CD Pipeline (Day 2, ~1 hour)

### 6.1 GitHub Repository Setup

1. Go to your repo → **Settings → Environments**
2. Create environment: `development` (no protection rules needed)
3. Create environment: `production` (add required reviewers)
4. Add all secrets (see Phase 2 outputs)

### 6.2 Trigger your first CI run

```bash
git checkout -b feature/test-ci
echo "# test" >> README.md
git add README.md
git commit -m "test: trigger CI pipeline"
git push origin feature/test-ci
# Open a PR → CI workflow runs
```

All jobs should be green:
- lint-python
- lint-terraform
- lint-yaml
- test
- docker-build-and-scan
- iac-security-scan

### 6.3 Trigger your first dev deployment

```bash
# Merge the PR to main → deploy-dev.yml runs automatically
# Watch in GitHub Actions UI
```

### 6.4 Trigger a prod deployment

```bash
# In GitHub UI: Actions → Deploy to Production → Run workflow
# Enter image_tag (from dev deploy) and reason
# Approve in the production environment gate
```

---

## Phase 7: Monitoring and Alerting (Day 2, ~30 min)

### 7.1 Configure Grafana

1. Open Grafana URL: `http://<monitoring-ip>:3000`
2. Login: admin / (set via SSM or defaults to `changeme123!`)
3. Verify Prometheus datasource is auto-provisioned
4. Import additional dashboards:
   - Node Exporter Full: dashboard ID `1860`
   - Python Flask: search for Flask dashboards

### 7.2 Test an alert

```bash
# Generate some errors to trigger the error rate alarm
for i in {1..100}; do
  curl -s "http://$ALB_URL/api/items/99999" > /dev/null
done

# Check CloudWatch alarms
aws cloudwatch describe-alarms \
  --state-value ALARM \
  --query 'MetricAlarms[*].{Name:AlarmName,Reason:StateReason}' \
  --output table
```

---

## Phase 8: Disaster Recovery

### 8.1 Dry-run the DR runbook

```bash
bash scripts/dr-failover.sh --env dev --dry-run
# Review each step — understand what it does
```

### 8.2 Practice a full DR drill (in dev)

```bash
# Step 1: Simulate primary region failure (don't actually stop it!)
# Step 2: Run the failover (reads replica in us-west-2)
DR_REGION=us-west-2 PRIMARY_REGION=us-east-1 \
  bash scripts/dr-failover.sh --env dev

# Step 3: Verify app works in DR region
# Step 4: Run failback when primary recovers
```

### 8.3 Document your RTO/RPO

After the drill, record:
- Time from failure detection to failover complete = **your actual RTO**
- Time of last backup vs failure point = **your actual RPO**

---

## Cleanup

To avoid unexpected AWS charges when not using the infrastructure:

```bash
# Destroy dev environment
cd terraform/environments/dev
terraform destroy

# Destroy global IAM (removes OIDC provider)
cd terraform/global/iam
terraform destroy

# S3 state bucket must be manually emptied and deleted
aws s3 rm s3://awsdevops-tf-state-<account-id> --recursive
aws s3api delete-bucket --bucket awsdevops-tf-state-<account-id>
aws dynamodb delete-table --table-name awsdevops-tf-locks
```

---

## Troubleshooting

| Symptom | Likely Cause | Fix |
|---|---|---|
| `terraform init` fails | S3 backend bucket doesn't exist | Run `bootstrap.sh` first |
| Ansible inventory empty | `aws_ec2` plugin not installed | `pip install boto3; ansible-galaxy collection install amazon.aws` |
| ALB health checks failing | App port mismatch | Check `app_port` variable matches Dockerfile EXPOSE |
| ECR push denied | IAM role missing ECR permission | Check `github_actions_dev_deploy` policy in global/iam |
| GuardDuty already enabled | Re-running in existing account | Import existing detector: `terraform import aws_guardduty_detector.main <id>` |
| RDS creation slow | Normal — takes 10–15 min | Wait or check `terraform apply` output |
