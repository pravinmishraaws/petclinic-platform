#!/usr/bin/env bash
# Print the ALB URL for the API Gateway ingress (PETPLAT-30).
#
# Usage: scripts/get-alb-url.sh [dev|prod]   (default: dev)
set -euo pipefail

ENV="${1:-dev}"
case "$ENV" in dev|prod) ;; *) echo "ERROR: env must be dev or prod" >&2; exit 1 ;; esac

HOST="$(kubectl get ingress api-gateway -n "petclinic-${ENV}" \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"

if [ -z "$HOST" ]; then
  echo "ALB hostname not available yet (provisioning takes 2-3 minutes)." >&2
  echo "Check: kubectl describe ingress api-gateway -n petclinic-${ENV}" >&2
  exit 1
fi
echo "http://${HOST}"
