output "rds_endpoint" {
  description = "RDS PostgreSQL endpoint (host:port). Used in POSTGRES_HOST env var injected into workflow-controller and argo-server pods."
  value       = aws_db_instance.workflow_postgres.endpoint
}

output "rds_address" {
  description = "RDS PostgreSQL hostname only (without port). Useful for separate host + port injection."
  value       = aws_db_instance.workflow_postgres.address
}

output "rds_port" {
  description = "RDS PostgreSQL port."
  value       = aws_db_instance.workflow_postgres.port
}

output "rds_secret_arn" {
  description = "ARN of the Secrets Manager secret containing RDS credentials. Referenced by the ESO ClusterSecretStore to sync POSTGRES_PASSWORD into the argo namespace K8s Secret."
  value       = aws_secretsmanager_secret.rds.arn
}

output "redis_primary_endpoint" {
  description = "ElastiCache Redis primary endpoint (write endpoint). Used by Argo Events RedisStream EventSource and webhook-gateway for XADD operations. Always points to master — required for RedisStream consumer groups."
  value       = aws_elasticache_replication_group.redis.primary_endpoint_address
}

output "redis_reader_endpoint" {
  description = "ElastiCache Redis reader endpoint. Suitable for read-only cache lookups from workflow executor pods."
  value       = aws_elasticache_replication_group.redis.reader_endpoint_address
}

output "redis_secret_arn" {
  description = "ARN of the Secrets Manager secret containing Redis AUTH token. Referenced by the ESO ClusterSecretStore to sync REDIS_AUTH_TOKEN into the argo-events namespace K8s Secret."
  value       = aws_secretsmanager_secret.redis.arn
}

output "artifacts_bucket_name" {
  description = "Name of the S3 artifacts bucket (PII data). Used in Argo Workflows artifactRepository config and workflow-controller IRSA policy."
  value       = aws_s3_bucket.artifacts.bucket
}

output "artifacts_bucket_arn" {
  description = "ARN of the S3 artifacts bucket."
  value       = aws_s3_bucket.artifacts.arn
}

output "logs_bucket_name" {
  description = "Name of the S3 logs bucket (operational, non-PII). Used for executor pod log archival."
  value       = aws_s3_bucket.logs.bucket
}

output "logs_bucket_arn" {
  description = "ARN of the S3 logs bucket."
  value       = aws_s3_bucket.logs.arn
}

output "workflow_controller_role_arn" {
  description = "ARN of the IRSA role for the workflow-controller ServiceAccount. Set as annotation on the workflow-controller-sa ServiceAccount in the argo namespace Helm chart."
  value       = aws_iam_role.workflow_controller.arn
}

output "rds_kms_key_arn" {
  description = "ARN of the KMS CMK used for RDS encryption. Exposed for cross-resource references (e.g., cross-region snapshot copy configuration)."
  value       = aws_kms_key.rds.arn
}

output "artifacts_pii_kms_key_arn" {
  description = "ARN of the PII artifacts KMS CMK. Used in Argo artifact repository encryptionOptions config."
  value       = aws_kms_key.artifacts_pii.arn
}

output "artifacts_pii_kms_key_alias" {
  description = "Alias of the PII artifacts KMS CMK. Used in Argo artifact repository kmsKeyId (alias form accepted)."
  value       = aws_kms_alias.artifacts_pii.name
}

output "rds_security_group_id" {
  description = "ID of the RDS security group. Can be referenced for additional ingress rules (e.g., jump host for DBA access)."
  value       = aws_security_group.rds.id
}

output "redis_security_group_id" {
  description = "ID of the Redis security group."
  value       = aws_security_group.redis.id
}
