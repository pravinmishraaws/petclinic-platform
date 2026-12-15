# EKS module (PETPLAT-12, 13, 14, 84)
# Cluster, IAM roles, OIDC provider, managed node group, access entries and
# managed add-ons. All-public design: cluster and nodes run in the public
# subnets and the vpc module's security groups are the perimeter (ADR-0001).
# See docs/technical-spec.md#eks-cluster and #irsa-roles.
#
# Files: main.tf (cluster, logging, OIDC), iam.tf (roles), node_group.tf,
# access.tf (access entries), addons.tf (managed add-ons + EBS CSI IRSA role).

data "aws_partition" "current" {}
data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

locals {
  name_prefix  = "${var.project}-${var.environment}"
  cluster_name = local.name_prefix

  # Caller tags first so the required tags (CLAUDE.md) can never be overridden.
  tags = merge(
    var.tags,
    {
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
    },
  )

  oidc_issuer_host = replace(aws_eks_cluster.main.identity[0].oidc[0].issuer, "https://", "")
}

# -----------------------------------------------------------------------------
# Control plane logging
# -----------------------------------------------------------------------------

# EKS writes control plane logs to this fixed log group name. Creating it here
# (before the cluster) sets a retention period; otherwise EKS creates it with
# "never expire" and logs accumulate cost indefinitely.
resource "aws_cloudwatch_log_group" "cluster" {
  #checkov:skip=CKV_AWS_158:CloudWatch Logs encrypts at rest by default; a CMK adds cost for a learning project
  #checkov:skip=CKV_AWS_338:Short retention is intentional to control cost (learning project)
  name              = "/aws/eks/${local.cluster_name}/cluster"
  retention_in_days = var.cluster_log_retention_days

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-logs" })
}

# -----------------------------------------------------------------------------
# EKS cluster
# -----------------------------------------------------------------------------

resource "aws_eks_cluster" "main" {
  #checkov:skip=CKV_AWS_58:EKS 1.28+ envelope-encrypts all Kubernetes API data by default (AWS owned key); a CMK adds cost
  #checkov:skip=CKV_AWS_39:Public endpoint is required by the all-public design (ADR-0001); restricted by endpoint_public_access_cidrs
  #checkov:skip=CKV_AWS_38:endpoint_public_access_cidrs is a required input with no default and rejects 0.0.0.0/0
  name     = local.cluster_name
  version  = var.cluster_version
  role_arn = aws_iam_role.cluster.arn

  enabled_cluster_log_types = var.cluster_log_types

  # STANDARD: when the version leaves standard support, EKS auto-upgrades the
  # control plane instead of moving it to extended support (6x the hourly price).
  upgrade_policy {
    support_type = "STANDARD"
  }

  access_config {
    authentication_mode = "API_AND_CONFIG_MAP"
    # Admin access is granted explicitly through access entries (access.tf),
    # so it is visible in code and not tied to whoever created the cluster.
    bootstrap_cluster_creator_admin_permissions = false
  }

  vpc_config {
    subnet_ids              = var.subnet_ids
    security_group_ids      = [var.cluster_sg_id]
    endpoint_public_access  = true
    endpoint_private_access = true # nodes reach the API server inside the VPC
    public_access_cidrs     = var.endpoint_public_access_cidrs
  }

  tags = merge(local.tags, { Name = local.cluster_name })

  depends_on = [
    aws_iam_role_policy_attachment.cluster_policy,
    aws_cloudwatch_log_group.cluster,
  ]
}

# -----------------------------------------------------------------------------
# OIDC provider for IRSA
# -----------------------------------------------------------------------------

# thumbprint_list is omitted: IAM obtains and validates the thumbprint for the
# EKS OIDC issuer itself.
resource "aws_iam_openid_connect_provider" "eks" {
  url            = aws_eks_cluster.main.identity[0].oidc[0].issuer
  client_id_list = ["sts.amazonaws.com"]

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-oidc" })
}
