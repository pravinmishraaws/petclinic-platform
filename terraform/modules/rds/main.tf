# RDS MySQL 8.0 — one instance with a single shared "petclinic" database used by the
# customers, visits and vets services — plus its master credentials in Secrets Manager.
# See docs/technical-spec.md#rds-database and #secrets-management

locals {
  name = "${var.project}-${var.environment}"

  # Required tags are merged last so callers cannot override them.
  tags = merge(
    var.tags,
    {
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
    },
  )

  # Enable autoscaling only when the ceiling is above the initial size
  # (RDS rejects a max that is not greater than allocated storage).
  max_allocated_storage = var.max_allocated_storage > var.allocated_storage ? var.max_allocated_storage : null
}

# --- Credentials ---------------------------------------------------------------

# The password lives in Terraform state (marked sensitive, but state is not encrypted by
# Terraform itself) — the S3 backend must keep encryption on and access tight.
resource "random_password" "master" {
  length = 24

  special = true
  # RDS MySQL forbids '/', '@', '"' and spaces in the master password; also avoids characters
  # that need escaping in JDBC URLs and shell commands.
  override_special = "!#$%^&*()-_=+[]{}<>:?"
  min_special      = 2
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
}

# Encrypted with the default AWS-managed key (aws/secretsmanager).
resource "aws_secretsmanager_secret" "rds" {
  name                    = "${var.project}/${var.environment}/rds-credentials"
  description             = "RDS MySQL master credentials for ${local.name}-mysql"
  recovery_window_in_days = var.secret_recovery_window_in_days

  tags = merge(local.tags, { Name = "${local.name}-rds-credentials" })
}

resource "aws_secretsmanager_secret_version" "rds" {
  secret_id = aws_secretsmanager_secret.rds.id

  secret_string = jsonencode({
    username = var.master_username
    password = random_password.master.result
  })
}

# --- Networking & parameters -----------------------------------------------------

resource "aws_db_subnet_group" "this" {
  name        = "${local.name}-db-subnet-group"
  description = "Subnets for ${local.name}-mysql"
  subnet_ids  = var.subnet_ids

  tags = merge(local.tags, { Name = "${local.name}-db-subnet-group" })
}

resource "aws_db_parameter_group" "this" {
  # name_prefix so a replacement can be created before the old group (in use) is deleted.
  name_prefix = "${local.name}-mysql80-"
  family      = "mysql8.0"
  description = "utf8mb4 character set for ${local.name}-mysql"

  parameter {
    name  = "character_set_server"
    value = "utf8mb4"
  }

  parameter {
    name  = "collation_server"
    value = "utf8mb4_unicode_ci"
  }

  # Without these the "slowquery" CloudWatch export would stay empty.
  parameter {
    name  = "slow_query_log"
    value = "1"
  }

  parameter {
    name  = "long_query_time"
    value = "2"
  }

  tags = merge(local.tags, { Name = "${local.name}-mysql80" })

  lifecycle {
    create_before_destroy = true
  }
}

# --- Logs ------------------------------------------------------------------------

# Created up front so retention applies; otherwise RDS auto-creates them with no expiry.
resource "aws_cloudwatch_log_group" "rds" {
  for_each = toset(["error", "slowquery"])

  name              = "/aws/rds/instance/${local.name}-mysql/${each.key}"
  retention_in_days = var.log_retention_days

  tags = merge(local.tags, { Name = "${local.name}-mysql-${each.key}-logs" })
}

# --- Instance --------------------------------------------------------------------

resource "aws_db_instance" "this" {
  identifier = "${local.name}-mysql"

  engine         = "mysql"
  engine_version = var.engine_version
  instance_class = var.instance_class

  db_name  = var.db_name
  username = var.master_username
  password = random_password.master.result
  port     = 3306

  allocated_storage     = var.allocated_storage
  max_allocated_storage = local.max_allocated_storage
  storage_type          = "gp2"
  storage_encrypted     = true # AWS-managed default key (aws/rds)

  multi_az               = var.multi_az
  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [var.security_group_id]
  parameter_group_name   = aws_db_parameter_group.this.name

  # Subnets are public (no NAT, ADR-0001) but the instance gets no public IP:
  # it is reachable only from the EKS node SG over the VPC.
  publicly_accessible = false

  backup_retention_period   = var.backup_retention_period
  copy_tags_to_snapshot     = true
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${local.name}-mysql-final"
  deletion_protection       = var.deletion_protection

  auto_minor_version_upgrade      = true
  enabled_cloudwatch_logs_exports = ["error", "slowquery"]

  tags = merge(local.tags, { Name = "${local.name}-mysql" })

  depends_on = [aws_cloudwatch_log_group.rds]
}
