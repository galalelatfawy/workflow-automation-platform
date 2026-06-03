# ---------------------------------------------------------------------------
# RDS PostgreSQL — Workflow Archive
#
# Purpose: Argo Workflows uses PostgreSQL as the workflow execution archive
# and history store. This is NOT the primary application DB — it is the
# workflow metadata store only.
#
# Sizing rationale (confirmed scale: < 100 executions/day):
#   Active dataset = 100/day x 30KB x 365-day retention = ~1.1 GB
#   shared_buffers (25% of 4GB t3.medium) = 1GB — fits entire working set
#   Peak connections = workflow-controller (5) + argo-server (5) + monitoring ≈ 15
#   db.t3.micro for dev/stg (1GB RAM, burstable, synthetic data only)
#   db.t3.medium for prd (4GB RAM, correct sizing — db.r6g.large is 4x over-provisioned)
# ---------------------------------------------------------------------------

locals {
  # Storage and deletion protection differ by environment.
  # prd: 20 GiB initial (active 13GB + WAL buffer), auto-scales to 100 GiB
  # dev/stg: 10 GiB (synthetic data, no retention requirements)
  rds_allocated_storage    = var.environment == "prd" ? 20 : 10
  rds_deletion_protection  = var.environment == "prd" ? true : false
}

resource "random_password" "rds" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}|;:,.<>?"
  # Exclude characters that cause issues in connection strings: @ / " '
}

# ---------------------------------------------------------------------------
# Subnet Group — spans all private AZs for Multi-AZ support
# ---------------------------------------------------------------------------

resource "aws_db_subnet_group" "workflow" {
  name        = "workflow-platform-${var.environment}"
  description = "Subnet group for workflow-platform RDS. Spans all private subnets to support Multi-AZ standby in a different AZ."
  subnet_ids  = var.private_subnet_ids

  tags = merge(var.tags, {
    Name = "workflow-platform-${var.environment}"
  })
}

# ---------------------------------------------------------------------------
# Parameter Group — enforce SSL connections
#
# require_ssl=1 ensures no unencrypted PostgreSQL connections are accepted.
# This satisfies both ISO 27001 control A.10.1.1 (encryption in transit)
# and the TLS-everywhere principle in the security design.
# ---------------------------------------------------------------------------

resource "aws_db_parameter_group" "workflow" {
  name        = "workflow-platform-pg15-${var.environment}"
  family      = "postgres15"
  description = "Workflow platform parameter group: enforces SSL and sets sensible defaults"

  parameter {
    name         = "require_ssl"
    value        = "1"
    apply_method = "pending-reboot"
  }

  parameter {
    name         = "log_min_duration_statement"
    value        = "1000"  # Log queries > 1s for slow-query monitoring in Datadog
    apply_method = "immediate"
  }

  parameter {
    name         = "log_connections"
    value        = "1"  # Audit trail for all connections (ISO 27001 A.12.4.1)
    apply_method = "immediate"
  }

  tags = var.tags
}

# ---------------------------------------------------------------------------
# RDS Instance
# ---------------------------------------------------------------------------

resource "aws_db_instance" "workflow_postgres" {
  identifier        = "workflow-platform-${var.environment}"
  engine            = "postgres"
  engine_version    = "15.4"
  instance_class    = var.rds_instance_class

  db_name  = "workflow_archive"
  username = "workflow_admin"
  password = random_password.rds.result

  db_subnet_group_name   = aws_db_subnet_group.workflow.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  parameter_group_name   = aws_db_parameter_group.workflow.name

  # Never publicly accessible — defense-in-depth with private subnets + SG
  publicly_accessible = false

  multi_az                = var.rds_multi_az
  backup_retention_period = var.rds_backup_retention
  backup_window           = "02:00-03:00"   # Low-traffic window (confirmed: peak is 08:00-17:00 CET)
  maintenance_window      = "sun:03:00-sun:04:00"

  storage_type          = "gp3"             # gp3: 3000 baseline IOPS, cheaper than io1 for this workload
  allocated_storage     = local.rds_allocated_storage
  max_allocated_storage = 100               # Auto-scale up to 100 GiB; prevents storage-full incidents

  # Encryption at rest with customer-managed CMK (ISO 27001 + GDPR requirement)
  storage_encrypted = true
  kms_key_id        = aws_kms_key.rds.arn

  deletion_protection       = local.rds_deletion_protection
  skip_final_snapshot       = !local.rds_deletion_protection  # prd always creates final snapshot
  final_snapshot_identifier = "workflow-platform-${var.environment}-final-${formatdate("YYYY-MM-DD", timestamp())}"

  # Performance Insights for Datadog query-level monitoring (ISO 27001 A.12.4 audit)
  performance_insights_enabled          = true
  performance_insights_kms_key_id       = aws_kms_key.rds.arn
  performance_insights_retention_period = var.environment == "prd" ? 731 : 7  # 2 years for prd

  enabled_cloudwatch_logs_exports = ["postgresql", "upgrade"]  # Required for Datadog RDS log integration

  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true

  tags = merge(var.tags, {
    Name = "workflow-platform-${var.environment}"
  })
}

# ---------------------------------------------------------------------------
# Secrets Manager — RDS credentials
#
# Secrets pipeline: Doppler -> ASM (this resource) -> ESO -> K8s Secret
# The K8s Secret mounts POSTGRES_PASSWORD as env var in argo-workflows pods.
# Path convention: workflow-platform/{env}/{resource} is consistent across all secrets.
# ---------------------------------------------------------------------------

resource "aws_secretsmanager_secret" "rds" {
  name        = "workflow-platform/${var.environment}/rds"
  description = "RDS credentials for workflow-platform ${var.environment}. Consumed by ESO ExternalSecret in argo namespace."
  kms_key_id  = aws_kms_key.rds.arn  # Encrypt the secret itself with RDS CMK

  # 7-day recovery window — prevents accidental permanent deletion
  recovery_window_in_days = 7

  tags = merge(var.tags, {
    Name = "workflow-platform/${var.environment}/rds"
  })
}

resource "aws_secretsmanager_secret_version" "rds" {
  secret_id = aws_secretsmanager_secret.rds.id

  secret_string = jsonencode({
    username = aws_db_instance.workflow_postgres.username
    password = random_password.rds.result
    host     = aws_db_instance.workflow_postgres.address
    port     = aws_db_instance.workflow_postgres.port
    dbname   = aws_db_instance.workflow_postgres.db_name
    # Connection string convenience field for apps that expect a single URL
    url = "postgresql://${aws_db_instance.workflow_postgres.username}:${random_password.rds.result}@${aws_db_instance.workflow_postgres.address}:${aws_db_instance.workflow_postgres.port}/${aws_db_instance.workflow_postgres.db_name}?sslmode=require"
  })
}
