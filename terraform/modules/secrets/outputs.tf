output "openai_secret_arn" {
  description = "Secrets Manager ARN for the OpenAI API key"
  value       = aws_secretsmanager_secret.openai_api_key.arn
}

output "config_server_git_username_secret_arn" {
  description = "Secrets Manager ARN for the Config Server Git username (null if not created)"
  value       = one(aws_secretsmanager_secret.config_server_git_username[*].arn)
}

output "config_server_git_password_secret_arn" {
  description = "Secrets Manager ARN for the Config Server Git password (null if not created)"
  value       = one(aws_secretsmanager_secret.config_server_git_password[*].arn)
}
