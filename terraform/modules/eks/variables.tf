variable "project" {
  description = "Project name, used in resource names and tags"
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

variable "cluster_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.36"
}

variable "subnet_ids" {
  description = "Subnet IDs for the cluster and node group (public subnets in at least 2 AZs)"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "EKS requires subnets in at least 2 availability zones."
  }
}

variable "cluster_sg_id" {
  description = "Additional security group attached to the cluster control-plane ENIs"
  type        = string
}

variable "node_sg_id" {
  description = "Security group attached to worker nodes (via launch template)"
  type        = string
}

variable "cluster_public_access_cidrs" {
  description = "CIDRs allowed to reach the public Kubernetes API endpoint. Restrict to known egress IPs where possible."
  type        = list(string)

  validation {
    condition     = length(var.cluster_public_access_cidrs) > 0
    error_message = "Provide at least one CIDR for the public API endpoint."
  }
}

variable "cluster_enabled_log_types" {
  description = "Control-plane log types sent to CloudWatch Logs"
  type        = list(string)
  default     = ["api", "audit", "authenticator"]
}

variable "cluster_log_retention_days" {
  description = "Retention in days for the cluster CloudWatch log group"
  type        = number
  default     = 30
}

variable "access_entries" {
  description = <<-EOT
    EKS access entries (kubectl access), keyed by a short name. Each entry maps an IAM
    principal ARN (role or user, NOT an assumed-role session ARN) to an EKS access policy.
    At least one entry is required because cluster-creator admin bootstrap is disabled,
    so access is fully declared in code.
    Example: { admin = { principal_arn = "arn:aws:iam::123456789012:role/Admin" } }
  EOT
  type = map(object({
    principal_arn = string
    policy_arn    = optional(string, "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy")
    access_scope  = optional(string, "cluster")
    namespaces    = optional(list(string), [])
  }))

  validation {
    condition     = length(var.access_entries) > 0
    error_message = "At least one access entry is required, otherwise nobody can reach the cluster."
  }

  validation {
    condition     = alltrue([for e in var.access_entries : !can(regex(":assumed-role/", e.principal_arn))])
    error_message = "principal_arn must be an IAM role or user ARN, not an assumed-role session ARN."
  }

  validation {
    condition     = alltrue([for e in var.access_entries : contains(["cluster", "namespace"], e.access_scope)])
    error_message = "access_scope must be \"cluster\" or \"namespace\"."
  }

  validation {
    condition     = alltrue([for e in var.access_entries : e.access_scope == "cluster" || length(e.namespaces) > 0])
    error_message = "namespaces must be non-empty when access_scope is \"namespace\"."
  }

  validation {
    condition     = alltrue([for e in var.access_entries : startswith(e.policy_arn, "arn:aws:eks::aws:cluster-access-policy/")])
    error_message = "policy_arn must be an EKS access policy ARN (arn:aws:eks::aws:cluster-access-policy/...)."
  }
}

# --- Node group ---

variable "node_instance_types" {
  description = "Instance types for the managed node group"
  type        = list(string)
  default     = ["t4g.small"]
}

variable "node_ami_type" {
  description = "AMI type for the managed node group"
  type        = string
  default     = "AL2023_ARM_64_STANDARD"
}

variable "node_capacity_type" {
  description = "Capacity type for the node group (ON_DEMAND or SPOT)"
  type        = string
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "node_capacity_type must be ON_DEMAND or SPOT."
  }
}

variable "node_min_size" {
  description = "Minimum node count"
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Maximum node count"
  type        = number
  default     = 4
}

variable "node_desired_size" {
  description = "Desired node count"
  type        = number
  default     = 2

  validation {
    condition     = var.node_desired_size >= 0
    error_message = "node_desired_size must be >= 0."
  }
}

variable "node_disk_size" {
  description = "Root EBS volume size in GB for worker nodes"
  type        = number
  default     = 20
}

variable "node_labels" {
  description = "Additional Kubernetes labels for nodes (environment and managed-by are always set)"
  type        = map(string)
  default     = {}
}

variable "node_taints" {
  description = "Kubernetes taints for nodes"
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

# --- Add-ons (pinned; verify with `aws eks describe-addon-versions`) ---

variable "addon_versions" {
  description = "Pinned EKS add-on versions. Must be compatible with cluster_version. Never use latest."
  type = object({
    coredns            = string
    kube_proxy         = string
    vpc_cni            = string
    aws_ebs_csi_driver = string
  })
  default = {
    coredns            = "v1.14.7-eksbuild.35"
    kube_proxy         = "v1.36.0-eksbuild.65"
    vpc_cni            = "v1.22.4-eksbuild.14"
    aws_ebs_csi_driver = "v1.69.0-eksbuild.1"
  }
}

variable "addon_resolve_conflicts" {
  description = "Conflict resolution for add-on create/update (OVERWRITE for initial setup)"
  type        = string
  default     = "OVERWRITE"

  validation {
    condition     = contains(["OVERWRITE", "PRESERVE", "NONE"], var.addon_resolve_conflicts)
    error_message = "addon_resolve_conflicts must be OVERWRITE, PRESERVE or NONE."
  }
}

variable "tags" {
  description = "Additional tags merged onto all resources"
  type        = map(string)
  default     = {}
}
