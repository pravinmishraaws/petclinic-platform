variable "project" {
  description = "Project name, used as the prefix for resource names"
  type        = string
  default     = "petclinic"

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.project))
    error_message = "project must use lowercase letters, digits and single hyphens (it is part of the ECR repository name)."
  }
}

variable "environment" {
  description = "Deployment environment (dev or prod)"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be \"dev\" or \"prod\"."
  }
}

variable "service_names" {
  description = "Service names; one repository is created per name under {project}-{environment}/"
  type        = list(string)

  validation {
    condition = (
      length(var.service_names) > 0 &&
      length(distinct(var.service_names)) == length(var.service_names) &&
      alltrue([for s in var.service_names : can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", s))])
    )
    error_message = "service_names must be a non-empty list of unique names using lowercase letters, digits and single hyphens."
  }
}

variable "image_tag_mutability" {
  description = "Tag mutability: MUTABLE (dev, tags can be re-pushed) or IMMUTABLE (prod, tags cannot be overwritten)"
  type        = string
  default     = "MUTABLE"

  validation {
    condition     = contains(["MUTABLE", "IMMUTABLE"], var.image_tag_mutability)
    error_message = "image_tag_mutability must be MUTABLE or IMMUTABLE."
  }
}

variable "force_delete" {
  description = "Allow Terraform to delete repositories that still contain images"
  type        = bool
  default     = false
}

variable "max_tagged_images" {
  description = "Number of most recent tagged images to keep in each repository"
  type        = number
  default     = 10

  validation {
    condition     = var.max_tagged_images >= 1 && floor(var.max_tagged_images) == var.max_tagged_images
    error_message = "max_tagged_images must be a whole number of 1 or more."
  }
}

variable "untagged_expiry_days" {
  description = "Days after which untagged images are deleted"
  type        = number
  default     = 7

  validation {
    condition     = var.untagged_expiry_days >= 1 && floor(var.untagged_expiry_days) == var.untagged_expiry_days
    error_message = "untagged_expiry_days must be a whole number of 1 or more."
  }
}

variable "tags" {
  description = "Additional tags applied to all resources"
  type        = map(string)
  default     = {}
}
