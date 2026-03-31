# A Day in the Life of a DevOps Engineer

This guide walks through a realistic DevOps workday using this project. Follow along
to practice real tasks and build muscle memory for the tools and workflows.

---

## Morning Routine (09:00)

### 1. Check Infrastructure Health

Start by reviewing overnight alerts and system health.

```bash
# Check CloudWatch alarms — any RED?
aws cloudwatch describe-alarms \
  --state-value ALARM \
  --region us-east-1 \
  --query 'MetricAlarms[*].{Name:AlarmName,Reason:StateReason}' \
  --output table

# Check ASG health — all instances In Service?
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names awsdevops-dev-app-asg \
  --query 'AutoScalingGroups[0].Instances[*].{ID:InstanceId,State:LifecycleState,Health:HealthStatus}' \
  --output table

# Check RDS status
aws rds describe-db-instances \
  --db-instance-identifier awsdevops-dev-db \
  --query 'DBInstances[0].{Status:DBInstanceStatus,AZ:AvailabilityZone,MultiAZ:MultiAZ}' \
  --output table

# Check ALB target group health
TG_ARN=$(aws ssm get-parameter --name /dev/alb/target-group-arn --query Parameter.Value --output text)
aws elbv2 describe-target-health --target-group-arn "$TG_ARN" \
  --query 'TargetHealthDescriptions[*].{ID:Target.Id,State:TargetHealth.State}' \
  --output table
```

### 2. Review Grafana Dashboards

Open Grafana (get the URL from SSM):
```bash
aws ssm get-parameter --name /dev/monitoring/grafana_url --query Parameter.Value --output text
```

Check:
- CPU utilisation on app servers (should be < 60%)
- Request rate and p95 latency
- Error rate (should be ~0%)
- RDS connections (should be well below `max_connections = 200`)

---

## Mid-Morning Task: Deploy a New Application Version (10:30)

### Scenario: A developer has merged a bug fix to main.

The `deploy-dev.yml` GitHub Actions workflow runs automatically.
As the DevOps engineer you monitor the pipeline and verify the deployment.

```bash
# 1. Watch the pipeline (via gh CLI or GitHub UI)
#    Each step should be green: ECR push → terraform apply → ansible deploy

# 2. After the workflow completes, verify the new version is live
APP_URL=$(aws elbv2 describe-load-balancers \
  --names awsdevops-dev-alb \
  --query 'LoadBalancers[0].DNSName' \
  --output text)

curl "http://$APP_URL/api/env"
# Expected: {"environment": "dev", "version": "<new-git-sha>", ...}

# 3. Verify health check
curl "http://$APP_URL/health"
# Expected: {"status": "healthy", ...}

# 4. Check CloudWatch logs for any errors post-deploy
aws logs tail /app/dev/application --since 10m --follow
```

### Trigger a Manual Deploy to Production

For prod, use the manual `deploy-prod.yml` workflow:
```bash
# In GitHub UI: Actions → Deploy to Production → Run workflow
# Fill in: image_tag = <sha from dev>, reason = "fix: resolve payment bug CVE-2024-1234"

# Or via gh CLI:
gh workflow run deploy-prod.yml \
  -f image_tag=abc1234 \
  -f reason="fix: resolve null pointer in checkout flow"
```

---

## Late Morning: Investigate an Alert (11:30)

### Scenario: SNS sends an email — "p95 latency > 2 seconds"

```bash
# 1. Check CloudWatch metrics for the spike
aws cloudwatch get-metric-statistics \
  --namespace AWS/ApplicationELB \
  --metric-name TargetResponseTime \
  --dimensions Name=LoadBalancer,Value=app/awsdevops-dev-alb/abc123 \
  --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%SZ) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%SZ) \
  --period 60 \
  --statistics p95 p99 \
  --output table

# 2. Check application logs for slow requests
aws logs filter-log-events \
  --log-group-name /app/dev/application \
  --start-time $(( $(date +%s) - 3600 ))000 \
  --filter-pattern "ERROR" \
  --query 'events[*].{Time:timestamp,Message:message}' \
  --output table | head -20

# 3. Check RDS metrics — is the DB slow?
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name DatabaseConnections \
  --dimensions Name=DBInstanceIdentifier,Value=awsdevops-dev-db \
  --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%SZ) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%SZ) \
  --period 60 \
  --statistics Maximum Average \
  --output table

# 4. Check RDS slow query log
aws logs filter-log-events \
  --log-group-name /aws/rds/instance/awsdevops-dev-db/slowquery \
  --start-time $(( $(date +%s) - 3600 ))000 \
  --query 'events[*].message' \
  --output text | head -20

# 5. If the issue is high load — manually scale out
aws autoscaling set-desired-capacity \
  --auto-scaling-group-name awsdevops-dev-app-asg \
  --desired-capacity 3 \
  --honor-cooldown
```

---

## After Lunch: Update Infrastructure Configuration (14:00)

### Scenario: Increase app server instance type in dev.

```bash
# 1. Edit the variable in environments/dev/variables.tf
#    (or create a terraform.tfvars file)
cat >> terraform/environments/dev/terraform.tfvars << 'EOF'
# Overrides for this sprint
EOF

# 2. Plan the change
cd terraform/environments/dev
terraform plan -var="instance_type=t3.medium" -out=scale-plan.tfplan

# 3. Review the plan — should only show LaunchTemplate change
#    The ASG instance_refresh will replace instances one-by-one

# 4. Apply
terraform apply scale-plan.tfplan

# 5. Watch instance refresh progress
aws autoscaling describe-instance-refreshes \
  --auto-scaling-group-name awsdevops-dev-app-asg \
  --query 'InstanceRefreshes[0].{Status:Status,Percentage:PercentageComplete}' \
  --output table
```

---

## Afternoon: Rotate Secrets (15:30)

### Scenario: Quarterly secret rotation — rotate the DB password.

```bash
# 1. Generate new password and store in Secrets Manager
NEW_PASSWORD=$(openssl rand -base64 24 | tr -d '+/=' | head -c 24)

# 2. Update the database password (AWS handles the rotation)
aws secretsmanager rotate-secret \
  --secret-id awsdevops/dev/db/password \
  --rotation-rules AutomaticallyAfterDays=90

# 3. For manual rotation — update RDS master password
aws rds modify-db-instance \
  --db-instance-identifier awsdevops-dev-db \
  --master-user-password "$NEW_PASSWORD" \
  --apply-immediately

# 4. Update Secrets Manager with the new value
aws secretsmanager put-secret-value \
  --secret-id awsdevops/dev/db/password \
  --secret-string "{\"password\": \"$NEW_PASSWORD\", \"username\": \"dbadmin\"}"

# 5. Trigger rolling restart of app servers (they read the secret at startup)
aws autoscaling start-instance-refresh \
  --auto-scaling-group-name awsdevops-dev-app-asg \
  --preferences 'MinHealthyPercentage=50,InstanceWarmup=120'
```

---

## Late Afternoon: Verify Backups (16:30)

```bash
# 1. List recent automated RDS snapshots
aws rds describe-db-snapshots \
  --db-instance-identifier awsdevops-dev-db \
  --snapshot-type automated \
  --query 'sort_by(DBSnapshots, &SnapshotCreateTime)[-3:].{ID:DBSnapshotIdentifier,Created:SnapshotCreateTime,Status:Status}' \
  --output table

# 2. Check AWS Backup recent recovery points
aws backup list-recovery-points-by-backup-vault \
  --backup-vault-name awsdevops-dev-backup-vault \
  --by-created-after $(date -u -d '24 hours ago' +%Y-%m-%dT%H:%M:%SZ) \
  --query 'RecoveryPoints[*].{Resource:ResourceArn,Status:Status,Created:CreationDate}' \
  --output table

# 3. Verify S3 cross-region replication is working
aws s3 ls s3://awsdevops-dev-data-dr-<account-id>/ --region us-west-2

# 4. Optionally run the Ansible backup playbook for a manual snapshot
cd ansible
ansible-playbook -i inventory/aws_ec2.yml playbooks/backup.yml \
  -e "environment=dev db_instance_id=awsdevops-dev-db aws_region=us-east-1"
```

---

## End of Day: Update Monitoring Configuration (17:00)

### Scenario: Add a new Prometheus alert rule.

```bash
# 1. SSH to monitoring server via SSM (no bastion needed)
MONITORING_ID=$(aws ec2 describe-instances \
  --filters "Name=tag:Role,Values=monitoring" "Name=tag:Environment,Values=dev" \
  --query 'Reservations[0].Instances[0].InstanceId' \
  --output text)

aws ssm start-session --target "$MONITORING_ID"

# 2. On the monitoring server — edit Prometheus config (or use Ansible)
# Then reload Prometheus (no restart needed):
curl -X POST http://localhost:9090/-/reload
```

Or use Ansible to push the config change:
```bash
cd ansible
ansible-playbook -i inventory/aws_ec2.yml playbooks/setup-monitoring.yml \
  --tags config \
  -e "environment=dev"
```

---

## End of Day: Review Security Findings (17:30)

```bash
# Check GuardDuty findings from today
aws guardduty list-detectors --query 'DetectorIds[0]' --output text | \
xargs -I{} aws guardduty list-findings \
  --detector-id {} \
  --finding-criteria '{"Criterion":{"updatedAt":{"Gt":'$(date -d '24 hours ago' +%s)'000}}}' \
  --query 'FindingIds' \
  --output text

# Check Security Hub CRITICAL and HIGH findings
aws securityhub get-findings \
  --filters '{"SeverityLabel":[{"Value":"CRITICAL","Comparison":"EQUALS"},{"Value":"HIGH","Comparison":"EQUALS"}],"WorkflowStatus":[{"Value":"NEW","Comparison":"EQUALS"}]}' \
  --query 'Findings[*].{Title:Title,Severity:Severity.Label,Resource:Resources[0].Id}' \
  --output table
```

---

## Weekly Task: Test Disaster Recovery (Friday)

```bash
# Run the DR failover in dry-run mode — review all steps
bash scripts/dr-failover.sh --env dev --dry-run

# Once confident — run against dev environment for a real test
# bash scripts/dr-failover.sh --env dev
# (After the test, failback to primary region)
```

---

## Key Mental Models for a DevOps Engineer

1. **Immutable infrastructure** — never SSH and manually patch; update Launch Templates and refresh ASG instances
2. **Everything as code** — config changes go through git, not manual console clicks
3. **Observability first** — check metrics and logs before assuming what's wrong
4. **Least privilege** — when adding a new AWS action, add it to the IAM policy, not AdministratorAccess
5. **Test DR regularly** — an untested backup is not a backup
6. **Automate the toil** — if you do it twice manually, script it; if you do it weekly, automate it in CI
