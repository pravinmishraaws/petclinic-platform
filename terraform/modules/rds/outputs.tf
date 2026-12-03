# Outputs for the rds module (see docs/technical-spec.md#terraform-modules).

output "endpoint" {
  description = "RDS endpoint hostname (without port)"
  value       = aws_db_instance.this.address
}

output "port" {
  description = "RDS port"
  value       = aws_db_instance.this.port
}

output "db_instance_id" {
  description = "RDS instance identifier"
  value       = aws_db_instance.this.identifier
}

output "db_name" {
  description = "Name of the shared application database"
  value       = aws_db_instance.this.db_name
}

output "secret_arn" {
  description = "Secrets Manager ARN of the RDS credentials secret (for External Secrets Operator and its IAM policy)"
  value       = aws_secretsmanager_secret.rds.arn
}

output "secret_name" {
  description = "Secrets Manager name of the RDS credentials secret (petclinic/<env>/rds-credentials)"
  value       = aws_secretsmanager_secret.rds.name
}
