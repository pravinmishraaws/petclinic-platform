#!/usr/bin/env bash
# Logs Docker in to this account's private ECR registry (PETPLAT-21).
# The login lasts 12 hours. Works on macOS and Linux.
# Usage: ./scripts/ecr-login.sh [--region us-east-1]
set -euo pipefail

REGION="us-east-1"

usage() {
  echo "Usage: $0 [--region <aws-region>]   (default: us-east-1)"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --region)
      [[ -n "${2:-}" ]] || { echo "Error: --region needs a value" >&2; exit 1; }
      REGION="$2"
      shift 2
      ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Error: unknown argument '$1'" >&2; usage >&2; exit 1 ;;
  esac
done

for cmd in aws docker; do
  command -v "${cmd}" >/dev/null || { echo "Error: '${cmd}' is not installed" >&2; exit 1; }
done

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

# The password goes through stdin so it never appears in the process list.
aws ecr get-login-password --region "${REGION}" \
  | docker login --username AWS --password-stdin "${REGISTRY}"

echo "Logged in to ${REGISTRY}"
