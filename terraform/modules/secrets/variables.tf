variable "project" {
  description = "Project name"
  type        = string
  default     = "petclinic"
}

variable "environment" {
  description = "Environment (dev or prod)"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "openai_api_key" {
  description = "OpenAI API key value for the GenAI service. Supply via TF_VAR_openai_api_key (never commit it). When null or empty, the secret is created without a value (no version) and ExternalSecrets that read it fail until a value is set."
  type        = string
  default     = null
  sensitive   = true
}

variable "config_server_git_username" {
  description = "Optional: Git username for a private Config Server repository. When null or empty, no secret is created."
  type        = string
  default     = null
  sensitive   = true
}

variable "config_server_git_password" {
  description = "Optional: Git password/token for a private Config Server repository. When null, no secret is created."
  type        = string
  default     = null
  sensitive   = true
}

variable "recovery_window_in_days" {
  description = "Days Secrets Manager keeps a deleted secret recoverable (0 = delete immediately, otherwise 7-30)"
  type        = number
  default     = 30

  validation {
    condition     = var.recovery_window_in_days == 0 || (var.recovery_window_in_days >= 7 && var.recovery_window_in_days <= 30)
    error_message = "recovery_window_in_days must be 0 or between 7 and 30."
  }
}

variable "tags" {
  description = "Additional tags"
  type        = map(string)
  default     = {}
}
