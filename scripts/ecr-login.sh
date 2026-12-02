#!/usr/bin/env bash
set -euo pipefail

#
# ecr-login.sh — Authenticate Docker to the ECR private registry
#
# Registry: <account-id>.dkr.ecr.<region>.amazonaws.com
# The login token is valid for 12 hours. Works on macOS and Linux (bash 3.2+).
# See docs/technical-spec.md#ecr-container-registry
#
# Usage:
#   ./scripts/ecr-login.sh                    # region: eu-central-1
#   ./scripts/ecr-login.sh --region eu-west-1
#

REGION="eu-central-1"

usage() {
  echo "Usage: $0 [--region <aws-region>]"
  echo "  --region   AWS region of the ECR registry (default: eu-central-1)"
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

for cmd in aws docker; do
  command -v "${cmd}" >/dev/null 2>&1 || { echo "ERROR: '${cmd}' is not installed or not on PATH" >&2; exit 1; }
done

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

echo "Logging in to ${REGISTRY}"
aws ecr get-login-password --region "${REGION}" \
  | docker login --username AWS --password-stdin "${REGISTRY}"
