# Input variables for the rds module (see docs/technical-spec.md#terraform-modules).

variable "project" {
  description = "Project name, used in resource names and the secret path"
  type        = string
  default     = "petclinic"

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.project))
    error_message = "project must be lowercase alphanumeric, optionally separated by '-'."
  }
}

variable "environment" {
  description = "Environment name (dev or prod)"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be \"dev\" or \"prod\"."
  }
}

variable "subnet_ids" {
  description = "Subnet IDs for the DB subnet group (must span at least two AZs)"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "RDS requires subnets in at least two availability zones."
  }
}

variable "security_group_id" {
  description = "ID of the RDS security group (created by the vpc module; allows 3306 from the EKS node SG only)"
  type        = string
}

variable "engine_version" {
  description = "MySQL engine version. \"8.0\" lets RDS pick the current 8.0 minor; minor upgrades are applied automatically."
  type        = string
  default     = "8.0"
}

variable "instance_class" {
  description = "RDS instance class (db.t4g.micro is Graviton and free-tier eligible)"
  type        = string
  default     = "db.t4g.micro"
}

variable "allocated_storage" {
  description = "Initial storage in GB"
  type        = number
  default     = 20

  validation {
    condition     = var.allocated_storage >= 20
    error_message = "allocated_storage must be at least 20 GB."
  }
}

variable "max_allocated_storage" {
  description = "Upper limit in GB for storage autoscaling. Must be greater than allocated_storage to enable autoscaling; if equal or lower, autoscaling is disabled."
  type        = number
  default     = 40
}

variable "multi_az" {
  description = "Multi-AZ deployment. false for both envs here (cost); enable in real production for automatic failover at roughly double the instance cost."
  type        = bool
  default     = false
}

variable "backup_retention_period" {
  description = "Automated backup retention in days (7 dev, 30 prod)"
  type        = number
  default     = 7

  validation {
    condition     = var.backup_retention_period >= 1 && var.backup_retention_period <= 35
    error_message = "backup_retention_period must be between 1 and 35 days."
  }
}

variable "skip_final_snapshot" {
  description = "Skip the final snapshot when the instance is deleted (true for dev, false for prod)"
  type        = bool
  default     = true
}

variable "deletion_protection" {
  description = "Prevent the instance from being deleted"
  type        = bool
  default     = false
}

variable "db_name" {
  description = "Name of the single shared database used by the customers, visits and vets services"
  type        = string
  default     = "petclinic"
}

variable "master_username" {
  description = "Master username (stored with the generated password in Secrets Manager)"
  type        = string
  default     = "petclinic"
}

variable "secret_recovery_window_in_days" {
  description = "Days Secrets Manager keeps the secret after deletion (0 = delete immediately, so dev can be torn down and re-created under the same name)"
  type        = number
  default     = 7

  validation {
    condition     = var.secret_recovery_window_in_days == 0 || (var.secret_recovery_window_in_days >= 7 && var.secret_recovery_window_in_days <= 30)
    error_message = "secret_recovery_window_in_days must be 0 or between 7 and 30."
  }
}

variable "log_retention_days" {
  description = "Retention in days for the RDS error and slow-query CloudWatch log groups"
  type        = number
  default     = 7

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365], var.log_retention_days)
    error_message = "log_retention_days must be a value CloudWatch Logs accepts (e.g. 7, 14, 30, 90)."
  }
}

variable "tags" {
  description = "Additional tags applied to all resources"
  type        = map(string)
  default     = {}
}
