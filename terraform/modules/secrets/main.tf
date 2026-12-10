# Non-RDS application secrets (PETPLAT-33). RDS credentials are owned by the rds module.
# Secrets use the default aws/secretsmanager KMS key. Values come in as sensitive variables;
# they end up in Terraform state, so keep the state bucket private and encrypted.

locals {
  prefix = "${var.project}/${var.environment}"

  tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  })

  # Whether a (non-empty) value was supplied is not itself sensitive.
  has_openai_api_key = nonsensitive(var.openai_api_key != null && var.openai_api_key != "")
  has_git_username   = nonsensitive(var.config_server_git_username != null && var.config_server_git_username != "")
  has_git_password   = nonsensitive(var.config_server_git_password != null && var.config_server_git_password != "")
}

# --- OpenAI API key (plaintext) ---

resource "aws_secretsmanager_secret" "openai_api_key" {
  name                    = "${local.prefix}/openai-api-key"
  description             = "OpenAI API key for the GenAI service (${var.environment})"
  recovery_window_in_days = var.recovery_window_in_days
  tags                    = local.tags
}

resource "aws_secretsmanager_secret_version" "openai_api_key" {
  count = local.has_openai_api_key ? 1 : 0

  secret_id     = aws_secretsmanager_secret.openai_api_key.id
  secret_string = var.openai_api_key
}

# --- Optional: Config Server Git credentials ---

resource "aws_secretsmanager_secret" "config_server_git_username" {
  count = local.has_git_username ? 1 : 0

  name                    = "${local.prefix}/config-server/git-username"
  description             = "Git username for the Config Server repository (${var.environment})"
  recovery_window_in_days = var.recovery_window_in_days
  tags                    = local.tags
}

resource "aws_secretsmanager_secret_version" "config_server_git_username" {
  count = local.has_git_username ? 1 : 0

  secret_id     = aws_secretsmanager_secret.config_server_git_username[0].id
  secret_string = var.config_server_git_username
}

resource "aws_secretsmanager_secret" "config_server_git_password" {
  count = local.has_git_password ? 1 : 0

  name                    = "${local.prefix}/config-server/git-password"
  description             = "Git password/token for the Config Server repository (${var.environment})"
  recovery_window_in_days = var.recovery_window_in_days
  tags                    = local.tags
}

resource "aws_secretsmanager_secret_version" "config_server_git_password" {
  count = local.has_git_password ? 1 : 0

  secret_id     = aws_secretsmanager_secret.config_server_git_password[0].id
  secret_string = var.config_server_git_password
}
