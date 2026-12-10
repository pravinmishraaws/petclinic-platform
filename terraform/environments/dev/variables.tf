variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "eu-central-1"
}

variable "environment" {
  description = "Deployment environment (dev or prod)"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be \"dev\" or \"prod\"."
  }
}

variable "project" {
  description = "Project name, used in resource names and tags"
  type        = string
  default     = "petclinic"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for the public subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "availability_zones" {
  description = "Availability zones for the public subnets"
  type        = list(string)
  default     = ["eu-central-1a", "eu-central-1b"]
}

variable "eks_cluster_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.36"
}

variable "eks_public_access_cidrs" {
  description = "CIDRs allowed to reach the public EKS API endpoint (set in terraform.tfvars, e.g. your egress IP as x.x.x.x/32). No default on purpose."
  type        = list(string)
}

variable "eks_additional_access_entries" {
  description = "Extra kubectl access entries keyed by name (IAM role/user ARN + access policy). See modules/eks variable access_entries."
  type = map(object({
    principal_arn = string
    policy_arn    = optional(string, "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy")
    access_scope  = optional(string, "cluster")
    namespaces    = optional(list(string), [])
  }))
  default = {}

  validation {
    condition     = !contains(keys(var.eks_additional_access_entries), "deployer")
    error_message = "The key \"deployer\" is reserved for the deploying principal; choose another name."
  }
}

variable "service_names" {
  description = "Application services that each get an ECR repository"
  type        = list(string)
  default = [
    "config-server",
    "discovery-server",
    "api-gateway",
    "customers-service",
    "visits-service",
    "vets-service",
    "genai-service",
    "admin-server",
  ]
}

variable "ecr_image_tag_mutability" {
  description = "ECR tag mutability: MUTABLE in dev (re-push the same tag), IMMUTABLE in prod"
  type        = string
  default     = "MUTABLE"

  validation {
    condition     = contains(["MUTABLE", "IMMUTABLE"], var.ecr_image_tag_mutability)
    error_message = "ecr_image_tag_mutability must be MUTABLE or IMMUTABLE."
  }
}

variable "openai_api_key" {
  description = "OpenAI API key for the GenAI service. Set via TF_VAR_openai_api_key; null creates the secret without a value."
  type        = string
  default     = null
  sensitive   = true
}

variable "config_server_git_username" {
  description = "Optional Git username for a private Config Server repo (TF_VAR_config_server_git_username)"
  type        = string
  default     = null
  sensitive   = true
}

variable "config_server_git_password" {
  description = "Optional Git password/token for a private Config Server repo (TF_VAR_config_server_git_password)"
  type        = string
  default     = null
  sensitive   = true
}
