# EKS managed add-ons (PETPLAT-84).
#
# Versions are pinned in var.addon_versions (never "latest"). Conflict
# resolution is OVERWRITE on create (initial setup, per PETPLAT-84 and the
# spec), which adopts the self-managed copies EKS installs with the cluster.
# Updates use PRESERVE so a version upgrade keeps any in-cluster settings.
# Upgrade procedure:
# docs/runbook.md#procedure-upgrade-eks-add-on-versions

# -----------------------------------------------------------------------------
# Networking add-ons: needed before nodes can become Ready
# -----------------------------------------------------------------------------

resource "aws_eks_addon" "vpc_cni" {
  cluster_name                = aws_eks_cluster.main.name
  addon_name                  = "vpc-cni"
  addon_version               = var.addon_versions.vpc_cni
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"

  tags = local.tags
}

resource "aws_eks_addon" "kube_proxy" {
  cluster_name                = aws_eks_cluster.main.name
  addon_name                  = "kube-proxy"
  addon_version               = var.addon_versions.kube_proxy
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"

  tags = local.tags
}

# -----------------------------------------------------------------------------
# Workload add-ons: their pods need nodes, so they wait for the node group
# -----------------------------------------------------------------------------

resource "aws_eks_addon" "coredns" {
  cluster_name                = aws_eks_cluster.main.name
  addon_name                  = "coredns"
  addon_version               = var.addon_versions.coredns
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"

  tags = local.tags

  depends_on = [aws_eks_node_group.main]
}

resource "aws_eks_addon" "ebs_csi_driver" {
  cluster_name                = aws_eks_cluster.main.name
  addon_name                  = "aws-ebs-csi-driver"
  addon_version               = var.addon_versions.aws_ebs_csi_driver
  service_account_role_arn    = aws_iam_role.ebs_csi.arn
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"

  tags = local.tags

  depends_on = [
    aws_eks_node_group.main,
    aws_iam_role_policy_attachment.ebs_csi,
  ]
}

# -----------------------------------------------------------------------------
# IRSA role for the EBS CSI driver (docs/technical-spec.md#irsa-roles)
# Trust is scoped to kube-system/ebs-csi-controller-sa only.
# -----------------------------------------------------------------------------

data "aws_iam_policy_document" "ebs_csi_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.eks.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:sub"
      values   = ["system:serviceaccount:kube-system:ebs-csi-controller-sa"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ebs_csi" {
  name               = "${local.name_prefix}-ebs-csi-role"
  description        = "IRSA role for the EBS CSI driver controller in ${local.cluster_name}"
  assume_role_policy = data.aws_iam_policy_document.ebs_csi_assume.json

  tags = merge(local.tags, { Name = "${local.name_prefix}-ebs-csi-role" })
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.ebs_csi.name
  policy_arn = "${local.aws_policy_prefix}/service-role/AmazonEBSCSIDriverPolicy"
}
