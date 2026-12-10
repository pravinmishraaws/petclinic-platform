output "backend_check" {
  value = "state is working"
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}

output "public_subnet_ids" {
  description = "Public subnet IDs"
  value       = module.vpc.public_subnet_ids
}

output "eks_cluster_sg_id" {
  description = "EKS cluster security group ID"
  value       = module.vpc.eks_cluster_sg_id
}

output "eks_node_sg_id" {
  description = "EKS node security group ID"
  value       = module.vpc.eks_node_sg_id
}

output "rds_sg_id" {
  description = "RDS security group ID"
  value       = module.vpc.rds_sg_id
}

output "alb_sg_id" {
  description = "ALB security group ID"
  value       = module.vpc.alb_sg_id
}

output "eks_cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "eks_cluster_endpoint" {
  description = "EKS API server endpoint"
  value       = module.eks.cluster_endpoint
}

output "eks_oidc_provider_arn" {
  description = "IAM OIDC provider ARN for IRSA"
  value       = module.eks.oidc_provider_arn
}

output "eks_oidc_provider_url" {
  description = "OIDC issuer host/path for IRSA trust conditions"
  value       = module.eks.oidc_provider_url
}

output "eks_node_group_name" {
  description = "Managed node group name"
  value       = module.eks.node_group_name
}

output "eks_node_role_arn" {
  description = "Node IAM role ARN"
  value       = module.eks.node_role_arn
}

output "eks_ebs_csi_role_arn" {
  description = "IRSA role ARN for the EBS CSI driver"
  value       = module.eks.ebs_csi_role_arn
}

output "eks_kubeconfig_command" {
  description = "Run this to configure kubectl"
  value       = module.eks.kubeconfig_command
}

output "internet_gateway_id" {
  description = "Internet Gateway ID"
  value       = module.vpc.internet_gateway_id
}

output "ecr_repository_urls" {
  description = "Map of service name to ECR repository URL"
  value       = module.ecr.repository_urls
}

output "ecr_repository_arns" {
  description = "Map of service name to ECR repository ARN"
  value       = module.ecr.repository_arns
}

output "rds_endpoint" {
  description = "RDS endpoint hostname"
  value       = module.rds.endpoint
}

output "rds_port" {
  description = "RDS port"
  value       = module.rds.port
}

output "rds_db_instance_id" {
  description = "RDS instance identifier"
  value       = module.rds.db_instance_id
}

output "rds_secret_arn" {
  description = "Secrets Manager ARN of the RDS credentials (for External Secrets Operator)"
  value       = module.rds.secret_arn
}

output "eks_lb_controller_role_arn" {
  description = "IRSA role ARN for the AWS Load Balancer Controller"
  value       = module.eks.lb_controller_role_arn
}

output "eks_eso_role_arn" {
  description = "IRSA role ARN for External Secrets Operator"
  value       = module.eks.eso_role_arn
}

output "secrets_openai_secret_arn" {
  description = "Secrets Manager ARN for the OpenAI API key"
  value       = module.secrets.openai_secret_arn
}

output "secrets_config_server_git_username_secret_arn" {
  description = "Secrets Manager ARN for the Config Server Git username (null if not created)"
  value       = module.secrets.config_server_git_username_secret_arn
}

output "secrets_config_server_git_password_secret_arn" {
  description = "Secrets Manager ARN for the Config Server Git password (null if not created)"
  value       = module.secrets.config_server_git_password_secret_arn
}
