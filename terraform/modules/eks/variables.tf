variable "project" {
  description = "Project name, used as the prefix for resource names"
  type        = string
  default     = "petclinic"
}

variable "environment" {
  description = "Deployment environment (dev or prod)"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be \"dev\" or \"prod\"."
  }
}

# -----------------------------------------------------------------------------
# Cluster (PETPLAT-12)
# -----------------------------------------------------------------------------

# The spec lists 1.29, which EKS no longer offers (end of extended support).
# PETPLAT-12 requires 1.29+; 1.37 is in standard support until 2027-11-30.
# Single source of truth: environments do not override this, and the pinned
# addon_versions below must match it.
variable "cluster_version" {
  description = "Kubernetes version for the EKS cluster (1.29 or later)"
  type        = string
  default     = "1.37"

  validation {
    condition     = can(regex("^1\\.\\d+$", var.cluster_version)) && tonumber(split(".", var.cluster_version)[1]) >= 29
    error_message = "cluster_version must be 1.29 or later, in the form 1.NN."
  }
}

variable "subnet_ids" {
  description = "Public subnet IDs for the cluster and node group (from the vpc module)"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "EKS requires subnets in at least 2 availability zones."
  }
}

variable "cluster_sg_id" {
  description = "Security group ID attached to the EKS control plane ENIs (from the vpc module)"
  type        = string
}

variable "node_sg_id" {
  description = "Security group ID attached to the worker nodes (from the vpc module)"
  type        = string
}

# Required, no default: the public API endpoint must never fall back to the
# whole internet because a tfvars value was forgotten (PETPLAT-12: "CIDR-restricted").
variable "endpoint_public_access_cidrs" {
  description = "IPv4 CIDRs allowed to reach the public API server endpoint, e.g. your own IP as x.x.x.x/32. 0.0.0.0/0 is rejected."
  type        = list(string)

  validation {
    condition = length(var.endpoint_public_access_cidrs) > 0 && alltrue([
      for c in var.endpoint_public_access_cidrs :
      can(regex("^\\d{1,3}(\\.\\d{1,3}){3}/\\d{1,2}$", c)) && can(cidrhost(c, 0)) && c != "0.0.0.0/0"
    ])
    error_message = "endpoint_public_access_cidrs must be one or more IPv4 CIDR blocks, and must not include 0.0.0.0/0."
  }
}

variable "cluster_log_types" {
  description = "Control plane log types sent to CloudWatch Logs"
  type        = list(string)
  default     = ["api", "audit", "authenticator"]

  validation {
    condition     = alltrue([for t in var.cluster_log_types : contains(["api", "audit", "authenticator", "controllerManager", "scheduler"], t)])
    error_message = "cluster_log_types may only contain api, audit, authenticator, controllerManager or scheduler."
  }
}

variable "cluster_log_retention_days" {
  description = "Retention in days for the control plane log group"
  type        = number
  default     = 7
}

# -----------------------------------------------------------------------------
# Access (PETPLAT-14)
# -----------------------------------------------------------------------------

variable "admin_principal_arns" {
  description = "Additional IAM user/role ARNs granted cluster-admin through EKS access entries. The principal running Terraform is always added."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for a in var.admin_principal_arns : can(regex("^arn:aws:iam::\\d{12}:(role|user)/[\\w+=,.@/-]+$", a))])
    error_message = "admin_principal_arns must be IAM role or user ARNs (arn:aws:iam::<account-id>:role/<name> or :user/<name>); account root and session ARNs are not accepted."
  }
}

# -----------------------------------------------------------------------------
# Managed node group (PETPLAT-13)
# -----------------------------------------------------------------------------

variable "node_instance_types" {
  description = "Instance types for the managed node group (ARM/Graviton to match the AMI type)"
  type        = list(string)
  default     = ["t4g.small"]
}

# The spec lists AL2_ARM_64; Amazon Linux 2 EKS AMIs are not published for
# Kubernetes 1.33+, so the ARM Amazon Linux 2023 AMI is used instead.
variable "node_ami_type" {
  description = "AMI type for the managed node group"
  type        = string
  default     = "AL2023_ARM_64_STANDARD"
}

variable "node_capacity_type" {
  description = "Capacity type for the managed node group (ON_DEMAND or SPOT)"
  type        = string
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "node_capacity_type must be ON_DEMAND or SPOT."
  }
}

variable "node_min_size" {
  description = "Minimum number of worker nodes"
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Maximum number of worker nodes"
  type        = number
  default     = 4
}

variable "node_desired_size" {
  description = "Desired number of worker nodes at creation"
  type        = number
  default     = 2
}

variable "node_disk_size" {
  description = "Root EBS volume size per node in GiB (20 GB fits the 30 GB EBS free tier)"
  type        = number
  default     = 20
}

variable "node_labels" {
  description = "Extra Kubernetes labels for the nodes, merged with the environment and managed-by labels"
  type        = map(string)
  default     = {}
}

variable "node_taints" {
  description = "Kubernetes taints for the nodes"
  type = list(object({
    key    = string
    value  = optional(string)
    effect = string
  }))
  default = []

  validation {
    condition     = alltrue([for t in var.node_taints : contains(["NO_SCHEDULE", "NO_EXECUTE", "PREFER_NO_SCHEDULE"], t.effect)])
    error_message = "Taint effect must be NO_SCHEDULE, NO_EXECUTE or PREFER_NO_SCHEDULE."
  }
}

# -----------------------------------------------------------------------------
# Managed add-ons (PETPLAT-84)
# -----------------------------------------------------------------------------

# Pinned versions (never "latest"). Defaults are the EKS default build for
# Kubernetes 1.37 (matches cluster_version). Upgrade procedure:
# docs/runbook.md#procedure-upgrade-eks-add-on-versions
variable "addon_versions" {
  description = "Pinned versions for the EKS managed add-ons"
  type = object({
    coredns            = string
    kube_proxy         = string
    vpc_cni            = string
    aws_ebs_csi_driver = string
  })
  default = {
    coredns            = "v1.14.7-eksbuild.42"
    kube_proxy         = "v1.37.0-eksbuild.45"
    vpc_cni            = "v1.23.3-eksbuild.2"
    aws_ebs_csi_driver = "v1.69.0-eksbuild.1"
  }
}

variable "tags" {
  description = "Additional tags applied to all resources"
  type        = map(string)
  default     = {}
}
