# IAM roles for the EKS control plane and worker nodes.
# AWS managed policies only, as listed in docs/technical-spec.md#eks-cluster.

locals {
  aws_policy_prefix = "arn:${data.aws_partition.current.partition}:iam::aws:policy"

  node_policies = {
    worker_node = "${local.aws_policy_prefix}/AmazonEKSWorkerNodePolicy"
    cni         = "${local.aws_policy_prefix}/AmazonEKS_CNI_Policy"
    ecr_read    = "${local.aws_policy_prefix}/AmazonEC2ContainerRegistryReadOnly"
  }
}

# -----------------------------------------------------------------------------
# Cluster role
# -----------------------------------------------------------------------------

data "aws_iam_policy_document" "cluster_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }

    # Confused-deputy protection: only EKS acting for this account.
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "cluster" {
  name               = "${local.name_prefix}-eks-cluster-role"
  description        = "EKS control plane role for ${local.cluster_name}"
  assume_role_policy = data.aws_iam_policy_document.cluster_assume.json

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-cluster-role" })
}

resource "aws_iam_role_policy_attachment" "cluster_policy" {
  role       = aws_iam_role.cluster.name
  policy_arn = "${local.aws_policy_prefix}/AmazonEKSClusterPolicy"
}

# -----------------------------------------------------------------------------
# Node role
# -----------------------------------------------------------------------------

data "aws_iam_policy_document" "node_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  name               = "${local.name_prefix}-eks-node-role"
  description        = "EKS managed node group role for ${local.cluster_name}"
  assume_role_policy = data.aws_iam_policy_document.node_assume.json

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-node-role" })
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = local.node_policies

  role       = aws_iam_role.node.name
  policy_arn = each.value
}
