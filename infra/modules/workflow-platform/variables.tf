variable "environment" {
  description = "Deployment environment (dev, stg, prd). Used in resource names and conditional logic for HA and retention settings."
  type        = string

  validation {
    condition     = contains(["dev", "stg", "prd"], var.environment)
    error_message = "environment must be one of: dev, stg, prd"
  }
}

variable "vpc_id" {
  description = "ID of the existing VPC where all resources will be deployed. VPC is managed by the networking remote state."
  type        = string
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs spanning all AZs. Used for RDS subnet group and ElastiCache subnet group. Private subnets have no IGW route, ensuring RDS and Redis are never internet-reachable."
  type        = list(string)
}

variable "eks_node_sg_id" {
  description = "Security Group ID attached to EKS worker nodes. Used as the sole ingress source for RDS (port 5432) and Redis (port 6379). All other inbound traffic is implicitly denied."
  type        = string
}

# ---------------------------------------------------------------------------
# RDS
# ---------------------------------------------------------------------------

variable "rds_instance_class" {
  description = "RDS instance class. db.t3.micro for dev/stg (non-prod, burstable fine), db.t3.medium for prd (fits entire 1.1GB working set in shared_buffers). Upgrade trigger: connections > 50 OR P95 latency > 50ms."
  type        = string
  default     = "db.t3.micro"
}

variable "rds_multi_az" {
  description = "Enable Multi-AZ standby for RDS. false for dev/stg (cost saving), true for prd (automatic failover ~60s, RTO < 15min SLO requirement)."
  type        = bool
  default     = false
}

variable "rds_backup_retention" {
  description = "Number of days to retain automated RDS backups. 7 for dev/stg, 30 for prd (enables PITR at 5-min granularity, covers RPO < 5min target)."
  type        = number
  default     = 7
}

# ---------------------------------------------------------------------------
# ElastiCache Redis
# ---------------------------------------------------------------------------

variable "redis_node_type" {
  description = "ElastiCache Redis node type. cache.t3.micro for dev/stg (single-node, non-HA), cache.t3.small for prd (1.37GB headroom for queue + TLS overhead). Redis serves dual role: Argo Events RedisStream EventSource queue (at-least-once) AND workflow executor caching."
  type        = string
  default     = "cache.t3.micro"
}

variable "redis_num_replicas" {
  description = "Number of read replicas in the replication group. 0 = single-node (dev/stg), 1 = 1 primary + 1 replica with automatic failover (prd). NOTE: Redis Cluster mode is intentionally NOT used — RedisStream EventSource requires master-only connection, incompatible with Redis Cluster."
  type        = number
  default     = 0
}

# ---------------------------------------------------------------------------
# Retention / Lifecycle
# ---------------------------------------------------------------------------

variable "pii_retention_days" {
  description = "Days to retain workflow artifacts in S3 (PII data bucket). 30 for dev, 365 for stg/prd. GDPR assumption: 1-year retention. Confirm with legal before changing prd value."
  type        = number
  default     = 30
}

variable "log_retention_days" {
  description = "Days to retain operational/technical logs in S3 (non-PII). 30 for dev, 365 for prd. Logs follow STANDARD -> IA -> GLACIER_IR tiering before expiry."
  type        = number
  default     = 30
}

# ---------------------------------------------------------------------------
# IRSA / EKS OIDC
# ---------------------------------------------------------------------------

variable "eks_oidc_provider_arn" {
  description = "ARN of the EKS OIDC provider (used to build IRSA trust policy for workflow-controller ServiceAccount). Format: arn:aws:iam::ACCOUNT:oidc-provider/oidc.eks.REGION.amazonaws.com/id/HASH"
  type        = string
  default     = ""
}

variable "eks_oidc_provider_url" {
  description = "URL of the EKS OIDC provider (without https://). Used in IRSA trust policy condition. Format: oidc.eks.eu-central-1.amazonaws.com/id/HASH"
  type        = string
  default     = ""
}

# ---------------------------------------------------------------------------
# Tags
# ---------------------------------------------------------------------------

variable "tags" {
  description = "Map of tags to apply to all resources. Should include at minimum: Owner, CostCenter, Environment, ManagedBy=terraform."
  type        = map(string)
  default     = {}
}
