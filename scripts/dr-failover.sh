#!/usr/bin/env bash
# dr-failover.sh — Disaster Recovery Runbook Script
#
# Automates the steps for promoting an RDS read replica to primary
# and updating application configuration during a regional failure.
#
# Usage:
#   bash scripts/dr-failover.sh --env prod --dry-run    # Show steps only
#   bash scripts/dr-failover.sh --env prod              # Execute failover
#
# Prerequisites:
#   - AWS CLI v2 with credentials for the DR region
#   - jq installed
#   - SSM Parameter Store values set for the environment

set -euo pipefail

DRY_RUN=false
ENV=""
DR_REGION="${DR_REGION:-us-west-2}"
PRIMARY_REGION="${PRIMARY_REGION:-us-east-1}"

usage() {
  echo "Usage: $0 --env <dev|prod> [--dry-run]"
  exit 1
}

while [[ $# -gt 0 ]]; do
  case $1 in
    --env) ENV="$2"; shift 2 ;;
    --dry-run) DRY_RUN=true; shift ;;
    *) usage ;;
  esac
done

[[ -z "$ENV" ]] && usage

run() {
  if [ "$DRY_RUN" = true ]; then
    echo "[DRY-RUN] $*"
  else
    echo "[EXEC] $*"
    eval "$@"
  fi
}

echo "=============================================="
echo " DR Failover Runbook — Environment: ${ENV}"
echo " Primary Region : ${PRIMARY_REGION}"
echo " DR Region      : ${DR_REGION}"
echo " Dry Run        : ${DRY_RUN}"
echo "=============================================="
echo ""

# --- Step 1: Verify the replica exists and is available ---
echo "==> Step 1: Locate RDS read replica in ${DR_REGION}"
REPLICA_ID="${ENV}-app-db-replica"

if [ "$DRY_RUN" = false ]; then
  REPLICA_STATUS=$(aws rds describe-db-instances \
    --db-instance-identifier "${REPLICA_ID}" \
    --region "${DR_REGION}" \
    --query 'DBInstances[0].DBInstanceStatus' \
    --output text 2>/dev/null || echo "NOT_FOUND")
  echo "    Replica status: ${REPLICA_STATUS}"
  if [ "${REPLICA_STATUS}" != "available" ]; then
    echo "[ERROR] Replica is not in 'available' state. Aborting."
    exit 1
  fi
else
  echo "[DRY-RUN] Would check replica '${REPLICA_ID}' in ${DR_REGION}"
fi

# --- Step 2: Promote the read replica to standalone primary ---
echo ""
echo "==> Step 2: Promote read replica '${REPLICA_ID}' to primary"
run "aws rds promote-read-replica \
  --db-instance-identifier '${REPLICA_ID}' \
  --region '${DR_REGION}'"

if [ "$DRY_RUN" = false ]; then
  echo "    Waiting for promotion to complete (this takes 3-10 minutes)..."
  aws rds wait db-instance-available \
    --db-instance-identifier "${REPLICA_ID}" \
    --region "${DR_REGION}"
  echo "    Promotion complete."
fi

# --- Step 3: Get the new primary endpoint ---
echo ""
echo "==> Step 3: Retrieve new DB endpoint"
if [ "$DRY_RUN" = false ]; then
  NEW_ENDPOINT=$(aws rds describe-db-instances \
    --db-instance-identifier "${REPLICA_ID}" \
    --region "${DR_REGION}" \
    --query 'DBInstances[0].Endpoint.Address' \
    --output text)
  echo "    New DB endpoint: ${NEW_ENDPOINT}"
else
  NEW_ENDPOINT="<promoted-replica-endpoint>.${DR_REGION}.rds.amazonaws.com"
  echo "[DRY-RUN] Would retrieve endpoint for ${REPLICA_ID}"
fi

# --- Step 4: Update SSM Parameter Store with new endpoint ---
echo ""
echo "==> Step 4: Update SSM Parameter '/${ENV}/db/endpoint'"
run "aws ssm put-parameter \
  --name '/${ENV}/db/endpoint' \
  --value '${NEW_ENDPOINT}' \
  --type String \
  --overwrite \
  --region '${DR_REGION}'"

# --- Step 5: Trigger rolling restart of app servers ---
echo ""
echo "==> Step 5: Initiate rolling instance refresh on ASG '${ENV}-app-asg'"
run "aws autoscaling start-instance-refresh \
  --auto-scaling-group-name '${ENV}-app-asg' \
  --preferences 'MinHealthyPercentage=50,InstanceWarmup=120' \
  --region '${DR_REGION}'"

# --- Step 6: Verify application health via ALB ---
echo ""
echo "==> Step 6: Health check — wait for ALB target group to stabilise"
ALB_TG_ARN_PARAM="/${ENV}/alb/target-group-arn"
if [ "$DRY_RUN" = false ]; then
  TG_ARN=$(aws ssm get-parameter --name "${ALB_TG_ARN_PARAM}" \
    --region "${DR_REGION}" --query 'Parameter.Value' --output text 2>/dev/null || echo "")
  if [ -n "$TG_ARN" ]; then
    echo "    Checking target group health..."
    aws elbv2 describe-target-health \
      --target-group-arn "${TG_ARN}" \
      --region "${DR_REGION}" \
      --query 'TargetHealthDescriptions[*].{Target:Target.Id,Health:TargetHealth.State}' \
      --output table
  else
    echo "    [WARN] Could not retrieve Target Group ARN from SSM. Check manually."
  fi
else
  echo "[DRY-RUN] Would check ALB target group health in ${DR_REGION}"
fi

# --- Step 7: Send notification ---
echo ""
echo "==> Step 7: Send SNS notification"
SNS_TOPIC_ARN_PARAM="/${ENV}/sns/alerts-topic-arn"
if [ "$DRY_RUN" = false ]; then
  SNS_ARN=$(aws ssm get-parameter --name "${SNS_TOPIC_ARN_PARAM}" \
    --region "${DR_REGION}" --query 'Parameter.Value' --output text 2>/dev/null || echo "")
  if [ -n "$SNS_ARN" ]; then
    aws sns publish \
      --topic-arn "${SNS_ARN}" \
      --subject "DR FAILOVER COMPLETE — ${ENV}" \
      --message "Disaster recovery failover to ${DR_REGION} completed. New DB endpoint: ${NEW_ENDPOINT}. Time: $(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      --region "${DR_REGION}"
    echo "    Notification sent."
  fi
else
  echo "[DRY-RUN] Would publish SNS DR completion notification"
fi

echo ""
echo "=============================================="
echo " Failover complete!"
echo ""
echo " Post-failover checklist:"
echo "   [ ] Verify application is serving traffic in ${DR_REGION}"
echo "   [ ] Update DNS (Route 53 health checks / manual CNAME update)"
echo "   [ ] Notify stakeholders"
echo "   [ ] Open incident ticket with timeline"
echo "   [ ] Schedule post-mortem"
echo "   [ ] Plan failback to primary region once it recovers"
echo "=============================================="
