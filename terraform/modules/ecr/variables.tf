# Input variables for the ecr module (see docs/technical-spec.md#terraform-modules).

variable "project" {
  description = "Project name, used as the repository namespace prefix (<project>-<environment>/<service>)"
  type        = string
  default     = "petclinic"

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.project))
    error_message = "project must be lowercase alphanumeric, optionally separated by '-' (it is used in repository names)."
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

variable "service_names" {
  description = "Service names to create one ECR repository for each, under the <project>-<environment>/ namespace"
  type        = list(string)

  validation {
    condition     = length(var.service_names) > 0 && length(var.service_names) == length(distinct(var.service_names))
    error_message = "service_names must be a non-empty list of unique names."
  }

  validation {
    condition     = alltrue([for s in var.service_names : can(regex("^[a-z0-9]+([._-][a-z0-9]+)*$", s))])
    error_message = "Each service name must be lowercase alphanumeric, optionally separated by '.', '_' or '-'."
  }
}

variable "image_tag_mutability" {
  description = "Tag mutability for all repositories: MUTABLE (dev, allows re-pushing a tag) or IMMUTABLE (prod, deployed tags cannot be overwritten)"
  type        = string

  validation {
    condition     = contains(["MUTABLE", "IMMUTABLE"], var.image_tag_mutability)
    error_message = "image_tag_mutability must be MUTABLE or IMMUTABLE."
  }
}

variable "tagged_images_to_keep" {
  description = "Number of most recent tagged images to retain per repository (older ones expire)"
  type        = number
  default     = 10

  validation {
    condition     = var.tagged_images_to_keep >= 1
    error_message = "tagged_images_to_keep must be at least 1."
  }
}

variable "untagged_expiry_days" {
  description = "Days after push before untagged images expire"
  type        = number
  default     = 7

  validation {
    condition     = var.untagged_expiry_days >= 1
    error_message = "untagged_expiry_days must be at least 1."
  }
}

variable "tags" {
  description = "Additional tags applied to all resources"
  type        = map(string)
  default     = {}
}
