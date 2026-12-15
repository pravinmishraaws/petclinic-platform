variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment (dev or prod)"
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be \"dev\" or \"prod\"."
  }
}

variable "project" {
  description = "Project name, used as the prefix for resource names"
  type        = string
  default     = "petclinic"
}

# --- Networking (PETPLAT-10) — values from docs/technical-spec.md#vpc-network-design ---

variable "vpc_cidr" {
  description = "CIDR block for the prod VPC (non-overlapping with other environments)"
  type        = string
  default     = "10.1.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs, one per availability zone"
  type        = list(string)
  default     = ["10.1.1.0/24", "10.1.2.0/24"]
}

variable "availability_zones" {
  description = "Availability zones for the public subnets"
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

# --- EKS (PETPLAT-17) — values from docs/technical-spec.md#eks-cluster ---
# Kubernetes version and add-on versions are set once, in modules/eks/variables.tf.

# Required (no default): set it in terraform.tfvars. 0.0.0.0/0 is rejected.
variable "eks_endpoint_public_access_cidrs" {
  description = "IPv4 CIDRs allowed to reach the public EKS API endpoint, e.g. your own IP as x.x.x.x/32"
  type        = list(string)
}

variable "eks_admin_principal_arns" {
  description = "Extra IAM user/role ARNs given cluster-admin access (the principal running Terraform is always added)"
  type        = list(string)
  default     = []
}

variable "eks_node_instance_types" {
  description = "Instance types for the prod node group (ARM/Graviton)"
  type        = list(string)
  default     = ["t4g.small"]
}

variable "eks_node_min_size" {
  description = "Minimum node count for the prod node group"
  type        = number
  default     = 2
}

variable "eks_node_max_size" {
  description = "Maximum node count for the prod node group"
  type        = number
  default     = 4
}

variable "eks_node_desired_size" {
  description = "Desired node count for the prod node group at creation"
  type        = number
  default     = 2
}

# --- ECR (Epic E-4) — values from docs/technical-spec.md#ecr-container-registry ---

variable "ecr_service_names" {
  description = "Services that get an ECR repository under petclinic-prod/"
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

# Deployed tags can never be overwritten in prod (PETPLAT-19).
variable "ecr_image_tag_mutability" {
  description = "ECR tag mutability for prod"
  type        = string
  default     = "IMMUTABLE"

  validation {
    condition     = var.ecr_image_tag_mutability == "IMMUTABLE"
    error_message = "prod must use IMMUTABLE tags."
  }
}

# false so prod images cannot be deleted along with the repository.
variable "ecr_force_delete" {
  description = "Allow Terraform to delete prod repositories that still contain images"
  type        = bool
  default     = false
}
