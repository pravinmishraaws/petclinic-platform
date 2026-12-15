# --- Cluster (PETPLAT-12) ---

output "cluster_name" {
  description = "EKS cluster name"
  value       = aws_eks_cluster.main.name
}

output "cluster_arn" {
  description = "EKS cluster ARN"
  value       = aws_eks_cluster.main.arn
}

output "cluster_version" {
  description = "Kubernetes version of the cluster"
  value       = aws_eks_cluster.main.version
}

output "cluster_endpoint" {
  description = "EKS API server endpoint"
  value       = aws_eks_cluster.main.endpoint
}

output "cluster_ca_certificate" {
  description = "Cluster CA certificate (base64-encoded)"
  value       = aws_eks_cluster.main.certificate_authority[0].data
}

output "cluster_primary_security_group_id" {
  description = "Security group EKS creates and manages for the cluster"
  value       = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

output "oidc_provider_arn" {
  description = "IAM OIDC provider ARN, for IRSA trust policies"
  value       = aws_iam_openid_connect_provider.eks.arn
}

output "oidc_provider_url" {
  description = "OIDC issuer URL of the cluster"
  value       = aws_eks_cluster.main.identity[0].oidc[0].issuer
}

# --- Node group (PETPLAT-13) ---

output "node_group_name" {
  description = "Managed node group name"
  value       = aws_eks_node_group.main.node_group_name
}

output "node_role_arn" {
  description = "Node IAM role ARN"
  value       = aws_iam_role.node.arn
}

# --- Access (PETPLAT-14) ---

output "kubeconfig_command" {
  description = "Command that adds this cluster to your kubeconfig"
  value       = "aws eks update-kubeconfig --name ${aws_eks_cluster.main.name} --region ${data.aws_region.current.name}"
}

output "admin_principal_arns" {
  description = "IAM principals with cluster-admin access entries"
  value       = sort(tolist(local.admin_principal_arns))
}

# --- Add-ons (PETPLAT-84) ---

output "ebs_csi_role_arn" {
  description = "IRSA role ARN used by the EBS CSI driver"
  value       = aws_iam_role.ebs_csi.arn
}

output "addon_versions" {
  description = "Installed EKS managed add-on versions"
  value = {
    coredns            = aws_eks_addon.coredns.addon_version
    kube_proxy         = aws_eks_addon.kube_proxy.addon_version
    vpc_cni            = aws_eks_addon.vpc_cni.addon_version
    aws_ebs_csi_driver = aws_eks_addon.ebs_csi_driver.addon_version
  }
}
