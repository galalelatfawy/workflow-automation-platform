# ---------------------------------------------------------------------------
# ElastiCache Redis — Argo Events RedisStream EventSource Queue
#
# Redis serves DUAL roles in this architecture:
#   1. QUEUEING: Argo Events RedisStream EventSource (spec.redisStream) consumes
#      webhook/REST trigger events from Redis Streams via consumer groups.
#      Provides at-least-once delivery — events survive EventSource pod restart.
#   2. CACHING: Workflow executor pods cache intermediate API responses
#      (GET/SET with TTL) to avoid redundant external calls during retries.
#      Complements Argo's built-in memoize (which uses ConfigMaps).
#
# Single instance serves both roles: combined footprint at < 100 executions/day
# is queue ~3MB + cache ~50MB — well within cache.t3.small (1.37 GB).
#
# IMPORTANT: Redis Cluster mode is NOT used. spec.redisStream EventSource
# requires master-only connection — incompatible with Redis Cluster topology.
# prd uses replication group (1 primary + 1 replica) with automatic failover
# (~30s). EventSource reconnects automatically after failover.
# ---------------------------------------------------------------------------

resource "random_password" "redis_auth" {
  length  = 32
  special = false  # Redis AUTH tokens cannot contain spaces or special chars in some Redis versions
}

# ---------------------------------------------------------------------------
# Separate CMK for Redis at-rest encryption
# (plan2.md noted this should use a dedicated redis key, not reuse rds key)
# ---------------------------------------------------------------------------

resource "aws_kms_key" "redis" {
  description             = "CMK for ElastiCache Redis at-rest encryption (${var.environment}). Separate from RDS key for independent audit trail."
  enable_key_rotation     = true
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM Root Administration"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowKMSAdmins"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/kms-admins"
        }
        Action = [
          "kms:Create*", "kms:Describe*", "kms:Enable*", "kms:List*",
          "kms:Put*", "kms:Update*", "kms:Revoke*", "kms:Disable*",
          "kms:Get*", "kms:Delete*", "kms:ScheduleKeyDeletion", "kms:CancelKeyDeletion"
        ]
        Resource = "*"
      },
      {
        Sid    = "AllowElastiCacheService"
        Effect = "Allow"
        Principal = {
          Service = "elasticache.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:DescribeKey",
          "kms:CreateGrant"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "workflow-redis-${var.environment}"
    DataClassification = "operational"
  })
}

resource "aws_kms_alias" "redis" {
  name          = "alias/workflow-redis-${var.environment}"
  target_key_id = aws_kms_key.redis.key_id
}

# ---------------------------------------------------------------------------
# Subnet Group — spans all private AZs for replica placement
# ---------------------------------------------------------------------------

resource "aws_elasticache_subnet_group" "redis" {
  name        = "workflow-platform-${var.environment}"
  description = "Subnet group for workflow-platform Redis. Spans private subnets for replica placement in separate AZs."
  subnet_ids  = var.private_subnet_ids

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Replication Group
#
# num_cache_clusters = replicas + 1 (1 primary + N replicas)
# automatic_failover_enabled requires >= 2 nodes — conditional on replica count
# multi_az_enabled = true ensures primary and replica land in different AZs
# engine_version = "7.1" supports Redis Streams consumer groups (available since Redis 5.0)
# ---------------------------------------------------------------------------

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id = "workflow-platform-${var.environment}"
  description          = "Argo Events RedisStream EventSource queue + workflow executor cache for ${var.environment}"

  node_type          = var.redis_node_type
  num_cache_clusters = var.redis_num_replicas + 1  # 1 primary + N replicas

  # Conditional: automatic_failover_enabled requires num_cache_clusters >= 2
  automatic_failover_enabled = var.redis_num_replicas > 0
  multi_az_enabled           = var.redis_num_replicas > 0

  subnet_group_name  = aws_elasticache_subnet_group.redis.name
  security_group_ids = [aws_security_group.redis.id]

  # In-transit encryption is required — Argo Events RedisStream EventSource
  # connects via TLS (caCertSecret config). Without this, TLS config in
  # EventSource would fail to connect.
  transit_encryption_enabled = true

  at_rest_encryption_enabled = true
  kms_key_id                 = aws_kms_key.redis.arn

  # AUTH token: required when transit_encryption_enabled = true
  # Stored in ASM and injected as REDIS_AUTH_TOKEN K8s Secret key
  auth_token = random_password.redis_auth.result

  engine_version       = "7.1"
  parameter_group_name = "default.redis7"

  # Maintenance window: Sunday 04:00-05:00 UTC — after backup window, low traffic
  maintenance_window = "sun:04:00-sun:05:00"
  snapshot_window    = "03:00-04:00"

  # prd: keep 7 days of snapshots for recovery; dev/stg: 1 day (cost saving)
  snapshot_retention_limit = var.environment == "prd" ? 7 : 1

  # Log delivery — slow log to CloudWatch for Datadog Redis insights
  log_delivery_configuration {
    destination      = "/aws/elasticache/workflow-platform-${var.environment}/slow-log"
    destination_type = "cloudwatch-logs"
    log_format       = "text"
    log_type         = "slow-log"
  }

  apply_immediately = var.environment != "prd"  # Apply immediately in dev/stg; queue for prd maintenance

  tags = merge(var.tags, {
    Name = "workflow-platform-${var.environment}"
  })
}

# ---------------------------------------------------------------------------
# Secrets Manager — Redis AUTH token
#
# Secrets pipeline: Doppler -> ASM (this resource) -> ESO -> K8s Secret
# The K8s Secret exposes REDIS_AUTH_TOKEN to:
#   - Argo Events EventSource pods (password.key: REDIS_AUTH_TOKEN)
#   - webhook-gateway pods (REDIS_AUTH_TOKEN env var)
#   - Redis init Job (stream pre-creation before EventSource starts)
# ---------------------------------------------------------------------------

resource "aws_secretsmanager_secret" "redis" {
  name        = "workflow-platform/${var.environment}/redis"
  description = "Redis AUTH credentials for workflow-platform ${var.environment}. Consumed by ESO ExternalSecret in argo-events namespace."
  kms_key_id  = aws_kms_key.redis.arn

  recovery_window_in_days = 7

  tags = merge(var.tags, {
    Name = "workflow-platform/${var.environment}/redis"
  })
}

resource "aws_secretsmanager_secret_version" "redis" {
  secret_id = aws_secretsmanager_secret.redis.id

  secret_string = jsonencode({
    auth_token   = random_password.redis_auth.result
    # Primary endpoint for write operations (XADD, XREADGROUP).
    # RedisStream EventSource requires master-only — do NOT use the reader endpoint.
    host         = aws_elasticache_replication_group.redis.primary_endpoint_address
    port         = 6379
    reader_host  = aws_elasticache_replication_group.redis.reader_endpoint_address  # For read-only caching
  })
}
