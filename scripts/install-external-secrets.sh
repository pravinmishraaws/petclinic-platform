#!/usr/bin/env bash
# Install External Secrets Operator (ESO) on the EKS cluster for an environment
# (PETPLAT-34, PETPLAT-37).
#
# Usage: scripts/install-external-secrets.sh [dev|prod]   (default: dev)
#
# Prereqs: aws, kubectl, helm, terraform; `terraform apply` done for the env (provides the
# ESO IRSA role). The upstream release manifest hardcodes the `default` namespace, so the
# chart is rendered with `helm template` into `external-secrets` and applied with kubectl
# (server-side apply, because the CRDs are too large for client-side apply).
set -euo pipefail

ENV="${1:-dev}"
REGION="${AWS_REGION:-eu-central-1}"
CLUSTER="petclinic-${ENV}"
NAMESPACE="external-secrets"
ESO_CHART_VERSION="${ESO_CHART_VERSION:-2.15.0}"

case "$ENV" in dev|prod) ;; *) echo "ERROR: env must be dev or prod" >&2; exit 1 ;; esac
for bin in aws kubectl helm terraform; do
  command -v "$bin" >/dev/null || { echo "ERROR: $bin not found in PATH" >&2; exit 1; }
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROLE_ARN="$(terraform -chdir="$ROOT/terraform/environments/${ENV}" output -raw eks_eso_role_arn)"
echo "Cluster: $CLUSTER  Region: $REGION  ESO chart: $ESO_CHART_VERSION"
echo "IRSA role: $ROLE_ARN"

aws eks update-kubeconfig --name "$CLUSTER" --region "$REGION" >/dev/null

# 1. Namespace
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
kubectl label namespace "$NAMESPACE" \
  app.kubernetes.io/part-of=petclinic app.kubernetes.io/managed-by=kubectl --overwrite

# 2. CRDs + controller
helm repo add external-secrets https://charts.external-secrets.io >/dev/null 2>&1 || true
helm repo update external-secrets
helm template external-secrets external-secrets/external-secrets \
  --version "$ESO_CHART_VERSION" --namespace "$NAMESPACE" --set installCRDs=true \
  | kubectl apply --server-side --force-conflicts -f -

for d in external-secrets external-secrets-webhook external-secrets-cert-controller; do
  kubectl -n "$NAMESPACE" rollout status "deployment/$d" --timeout=240s
done
kubectl wait --for=condition=established --timeout=60s \
  crd/clustersecretstores.external-secrets.io crd/externalsecrets.external-secrets.io

# 3. ServiceAccount (IRSA) + ClusterSecretStore
kubectl apply -k "$ROOT/k8s/base/external-secrets/bootstrap"
kubectl -n "$NAMESPACE" annotate serviceaccount external-secrets-sa \
  "eks.amazonaws.com/role-arn=${ROLE_ARN}" --overwrite

kubectl get clustersecretstore aws-secrets-manager
echo "Done. Sync secrets next:"
echo "  dev:  kubectl apply -k k8s/base/external-secrets"
echo "  prod: kubectl apply -k k8s/overlays/prod/external-secrets"
