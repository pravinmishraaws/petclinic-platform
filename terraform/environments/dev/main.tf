locals {
  name_prefix = "${var.project}-${var.environment}"

  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# -----------------------------------------------------------------------------
# Networking (Epic E-2): VPC, public subnets, IGW, baseline security groups
# -----------------------------------------------------------------------------

module "vpc" {
  source = "../../modules/vpc"

  project             = var.project
  environment         = var.environment
  vpc_cidr            = var.vpc_cidr
  public_subnet_cidrs = var.public_subnet_cidrs
  availability_zones  = var.availability_zones
}

# -----------------------------------------------------------------------------
# EKS cluster (Epic E-3, PETPLAT-15): cluster, node group, access, add-ons
# -----------------------------------------------------------------------------

module "eks" {
  source = "../../modules/eks"

  project     = var.project
  environment = var.environment

  subnet_ids                   = module.vpc.subnet_ids
  cluster_sg_id                = module.vpc.eks_cluster_sg_id
  node_sg_id                   = module.vpc.eks_node_sg_id
  endpoint_public_access_cidrs = var.eks_endpoint_public_access_cidrs
  admin_principal_arns         = var.eks_admin_principal_arns

  node_instance_types = var.eks_node_instance_types
  node_min_size       = var.eks_node_min_size
  node_max_size       = var.eks_node_max_size
  node_desired_size   = var.eks_node_desired_size
}

# -----------------------------------------------------------------------------
# Container registry (Epic E-4, PETPLAT-20): one ECR repository per service
# -----------------------------------------------------------------------------

module "ecr" {
  source = "../../modules/ecr"

  project              = var.project
  environment          = var.environment
  service_names        = var.ecr_service_names
  image_tag_mutability = var.ecr_image_tag_mutability
  force_delete         = var.ecr_force_delete
}

# Module calls still to come: E-5 rds, E-6 dns, E-7 secrets
