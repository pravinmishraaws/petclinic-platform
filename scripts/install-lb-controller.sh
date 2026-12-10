#!/usr/bin/env bash
# Install the AWS Load Balancer Controller on the EKS cluster for an environment (PETPLAT-29).
#
# Usage: scripts/install-lb-controller.sh [dev|prod]   (default: dev)
#
# Prereqs: aws, kubectl, helm, terraform; `terraform apply` already done for the env
# (provides the IRSA role + VPC); kubeconfig is set up for the cluster.
set -euo pipefail

ENV="${1:-dev}"
REGION="${AWS_REGION:-eu-central-1}"
CLUSTER="petclinic-${ENV}"
NAMESPACE="kube-system"
SA_NAME="aws-load-balancer-controller"
CHART_VERSION="${LBC_CHART_VERSION:-}"   # empty = latest chart in the repo

case "$ENV" in dev|prod) ;; *) echo "ERROR: env must be dev or prod" >&2; exit 1 ;; esac
for bin in aws kubectl helm terraform; do
  command -v "$bin" >/dev/null || { echo "ERROR: $bin not found in PATH" >&2; exit 1; }
done

TF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../terraform/environments/${ENV}" && pwd)"
ROLE_ARN="$(terraform -chdir="$TF_DIR" output -raw eks_lb_controller_role_arn)"
VPC_ID="$(terraform -chdir="$TF_DIR" output -raw vpc_id)"
echo "Cluster: $CLUSTER  Region: $REGION  VPC: $VPC_ID"
echo "IRSA role: $ROLE_ARN"

aws eks update-kubeconfig --name "$CLUSTER" --region "$REGION" >/dev/null

# 1. Helm repo
helm repo add eks https://aws.github.io/eks-charts >/dev/null 2>&1 || true
helm repo update eks

# 2. CRDs from the same chart version we install (Helm does not upgrade CRDs itself)
helm show crds eks/aws-load-balancer-controller ${CHART_VERSION:+--version "$CHART_VERSION"}   | kubectl apply -f -

# 3. Install / upgrade the controller (creates the ServiceAccount annotated with the IRSA role
#    and the `alb` IngressClass)
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --namespace "$NAMESPACE" \
  ${CHART_VERSION:+--version "$CHART_VERSION"} \
  --set clusterName="$CLUSTER" \
  --set region="$REGION" \
  --set vpcId="$VPC_ID" \
  --set serviceAccount.create=true \
  --set serviceAccount.name="$SA_NAME" \
  --set "serviceAccount.annotations.eks\.amazonaws\.com/role-arn=${ROLE_ARN}" \
  --set createIngressClassResource=true \
  --set ingressClass=alb \
  --wait --timeout 5m

kubectl -n "$NAMESPACE" rollout status deployment/aws-load-balancer-controller --timeout=180s
kubectl get ingressclass alb
echo "Done. Apply the ingress next: kubectl apply -k k8s/base/ingress   (prod: k8s/overlays/prod/ingress)"
