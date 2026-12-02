#!/usr/bin/env bash
set -euo pipefail

#
# bootstrap-state.sh — Create the Terraform remote-state backend (one-time setup)
#
# Creates, if they do not already exist:
#   - S3 bucket   petclinic-terraform-state-<account-id>
#       versioning on, SSE-S3 (AES256) encryption, all 4 public-access blocks,
#       TLS-only bucket policy
#   - DynamoDB    petclinic-terraform-locks  (partition key: LockID, String)
#
# This runs OUTSIDE Terraform because Terraform needs the backend to exist
# before `terraform init`. Safe to run multiple times (idempotent).
# See docs/technical-spec.md#terraform-state-backend
#
# Usage:
#   ./scripts/bootstrap-state.sh                    # region: eu-central-1
#   ./scripts/bootstrap-state.sh --region eu-west-1
#

REGION="eu-central-1"
TABLE_NAME="petclinic-terraform-locks"

usage() {
  echo "Usage: $0 [--region <aws-region>]"
  echo "  --region   AWS region for the state backend (default: eu-central-1)"
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --region)
      [[ $# -ge 2 ]] || usage
      REGION="$2"
      shift 2
      ;;
    -h|--help) usage ;;
    *) echo "Unknown argument: $1"; usage ;;
  esac
done

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
BUCKET_NAME="petclinic-terraform-state-${ACCOUNT_ID}"

echo "Account: ${ACCOUNT_ID}"
echo "Region:  ${REGION}"
echo "Bucket:  ${BUCKET_NAME}"
echo "Table:   ${TABLE_NAME}"
echo ""

# --- S3 bucket ---------------------------------------------------------------
if aws s3api head-bucket --bucket "${BUCKET_NAME}" --region "${REGION}" 2>/dev/null; then
  echo "[skip] S3 bucket already exists"
else
  echo "[create] S3 bucket"
  if [[ "${REGION}" == "us-east-1" ]]; then
    aws s3api create-bucket --bucket "${BUCKET_NAME}" --region "${REGION}" >/dev/null
  else
    aws s3api create-bucket --bucket "${BUCKET_NAME}" --region "${REGION}" \
      --create-bucket-configuration "LocationConstraint=${REGION}" >/dev/null
  fi
fi

# The settings below are idempotent PUT calls, so they also repair drift.
echo "[apply] versioning, encryption, public access block, TLS-only policy, tags"

aws s3api put-bucket-versioning --bucket "${BUCKET_NAME}" \
  --versioning-configuration Status=Enabled

aws s3api put-bucket-encryption --bucket "${BUCKET_NAME}" \
  --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":true}]}'

aws s3api put-public-access-block --bucket "${BUCKET_NAME}" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

aws s3api put-bucket-policy --bucket "${BUCKET_NAME}" --policy "{
  \"Version\": \"2012-10-17\",
  \"Statement\": [{
    \"Sid\": \"DenyInsecureTransport\",
    \"Effect\": \"Deny\",
    \"Principal\": \"*\",
    \"Action\": \"s3:*\",
    \"Resource\": [\"arn:aws:s3:::${BUCKET_NAME}\", \"arn:aws:s3:::${BUCKET_NAME}/*\"],
    \"Condition\": {\"Bool\": {\"aws:SecureTransport\": \"false\"}}
  }]
}"

aws s3api put-bucket-tagging --bucket "${BUCKET_NAME}" --tagging \
  'TagSet=[{Key=Project,Value=petclinic},{Key=Environment,Value=shared},{Key=ManagedBy,Value=script}]'

# --- DynamoDB lock table -----------------------------------------------------
if aws dynamodb describe-table --table-name "${TABLE_NAME}" --region "${REGION}" >/dev/null 2>&1; then
  echo "[skip] DynamoDB table already exists"
else
  echo "[create] DynamoDB lock table"
  aws dynamodb create-table \
    --table-name "${TABLE_NAME}" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --sse-specification Enabled=true \
    --tags Key=Project,Value=petclinic Key=Environment,Value=shared Key=ManagedBy,Value=script \
    --region "${REGION}" >/dev/null
  aws dynamodb wait table-exists --table-name "${TABLE_NAME}" --region "${REGION}"
fi

echo ""
echo "Done. Initialise an environment with:"
echo "  cd terraform/environments/dev"
echo "  terraform init -backend-config=\"bucket=${BUCKET_NAME}\""
