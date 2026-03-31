#!/usr/bin/env bash
# bootstrap.sh — Create Terraform S3 backend bucket and DynamoDB lock table.
# Run this ONCE before your first `terraform init`.
#
# Usage:
#   export AWS_REGION=us-east-1
#   export PROJECT_NAME=myproject        # Used as prefix for resource names
#   bash scripts/bootstrap.sh
#
# Optional overrides:
#   export TF_STATE_BUCKET=my-custom-bucket-name
#   export TF_LOCK_TABLE=my-custom-lock-table

set -euo pipefail

AWS_REGION="${AWS_REGION:-us-east-1}"
PROJECT_NAME="${PROJECT_NAME:-awsdevops}"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
TF_STATE_BUCKET="${TF_STATE_BUCKET:-${PROJECT_NAME}-tf-state-${ACCOUNT_ID}}"
TF_LOCK_TABLE="${TF_LOCK_TABLE:-${PROJECT_NAME}-tf-locks}"

echo "==> Bootstrap Terraform Backend"
echo "    AWS Account : ${ACCOUNT_ID}"
echo "    Region      : ${AWS_REGION}"
echo "    S3 Bucket   : ${TF_STATE_BUCKET}"
echo "    DynamoDB    : ${TF_LOCK_TABLE}"
echo ""

# --- S3 State Bucket ---
if aws s3api head-bucket --bucket "${TF_STATE_BUCKET}" 2>/dev/null; then
  echo "[SKIP] S3 bucket '${TF_STATE_BUCKET}' already exists."
else
  echo "[CREATE] Creating S3 bucket '${TF_STATE_BUCKET}'..."
  if [ "${AWS_REGION}" = "us-east-1" ]; then
    aws s3api create-bucket \
      --bucket "${TF_STATE_BUCKET}" \
      --region "${AWS_REGION}"
  else
    aws s3api create-bucket \
      --bucket "${TF_STATE_BUCKET}" \
      --region "${AWS_REGION}" \
      --create-bucket-configuration LocationConstraint="${AWS_REGION}"
  fi

  # Enable versioning (required for state file history + recovery)
  aws s3api put-bucket-versioning \
    --bucket "${TF_STATE_BUCKET}" \
    --versioning-configuration Status=Enabled

  # Enable server-side encryption
  aws s3api put-bucket-encryption \
    --bucket "${TF_STATE_BUCKET}" \
    --server-side-encryption-configuration '{
      "Rules": [{
        "ApplyServerSideEncryptionByDefault": {
          "SSEAlgorithm": "aws:kms"
        },
        "BucketKeyEnabled": true
      }]
    }'

  # Block all public access
  aws s3api put-public-access-block \
    --bucket "${TF_STATE_BUCKET}" \
    --public-access-block-configuration \
      BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

  echo "[OK] S3 bucket created and hardened."
fi

# --- DynamoDB Lock Table ---
if aws dynamodb describe-table --table-name "${TF_LOCK_TABLE}" --region "${AWS_REGION}" 2>/dev/null; then
  echo "[SKIP] DynamoDB table '${TF_LOCK_TABLE}' already exists."
else
  echo "[CREATE] Creating DynamoDB lock table '${TF_LOCK_TABLE}'..."
  aws dynamodb create-table \
    --table-name "${TF_LOCK_TABLE}" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --region "${AWS_REGION}"

  aws dynamodb wait table-exists --table-name "${TF_LOCK_TABLE}" --region "${AWS_REGION}"
  echo "[OK] DynamoDB lock table created."
fi

echo ""
echo "==> Bootstrap complete!"
echo ""
echo "Add the following backend configuration to your environment's backend.tf:"
echo ""
echo '  terraform {'
echo '    backend "s3" {'
echo "      bucket         = \"${TF_STATE_BUCKET}\""
echo "      key            = \"<env>/terraform.tfstate\""
echo "      region         = \"${AWS_REGION}\""
echo "      dynamodb_table = \"${TF_LOCK_TABLE}\""
echo '      encrypt        = true'
echo '    }'
echo '  }'
