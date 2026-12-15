# kubectl access (PETPLAT-14).
#
# EKS access entries grant cluster-admin to the IAM principal running
# Terraform plus any extra principals in var.admin_principal_arns.
# To add a user or role: docs/runbook.md#procedure-grant-kubectl-access-to-an-iam-user-or-role

# Resolves an assumed-role session ARN to its IAM role ARN; returns the user
# ARN unchanged for IAM users.
data "aws_iam_session_context" "current" {
  arn = data.aws_caller_identity.current.arn
}

locals {
  admin_principal_arns = toset(concat(
    [data.aws_iam_session_context.current.issuer_arn],
    var.admin_principal_arns,
  ))
}

resource "aws_eks_access_entry" "admin" {
  for_each = local.admin_principal_arns

  cluster_name  = aws_eks_cluster.main.name
  principal_arn = each.value
  type          = "STANDARD"

  tags = local.tags
}

resource "aws_eks_access_policy_association" "admin" {
  for_each = local.admin_principal_arns

  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_eks_access_entry.admin[each.key].principal_arn
  policy_arn    = "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}
