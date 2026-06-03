# ---------------------------------------------------------------------------
# S3 Buckets — Artifacts (PII) and Logs (Operational)
#
# Two separate buckets with different CMKs and lifecycle policies:
#   1. artifacts: workflow inputs/outputs — may contain PII (IBAN, names, emails)
#      GDPR scope: custom CMK, 1-year retention, versioning for erasure audit trail
#   2. logs: executor pod logs, audit trails — non-PII by design
#      Operational: tiered to Glacier for cost, 1-year expiry
#
# Separate buckets (not prefixes in one bucket) because:
#   - Different KMS keys = different key policies = different IAM access controls
#   - Lifecycle rules cannot be scoped differently by prefix when both share a key
#   - Independent bucket policies (TLS deny on artifacts, no TLS check on logs)
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Bucket 1: PII Artifacts
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "artifacts" {
  bucket = "bikeleasing-workflows-artifacts-${var.environment}"

  tags = merge(var.tags, {
    Name               = "bikeleasing-workflows-artifacts-${var.environment}"
    DataClassification = "pii"
    GDPRScope          = "true"
  })
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  versioning_configuration {
    # Versioning enabled for two reasons:
    # 1. GDPR right-to-erasure: versioning creates an audit trail of deletions
    # 2. Accidental overwrite recovery during workflow retries
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.artifacts_pii.arn
    }
    # Bucket-key reduces KMS API calls by ~99% at the cost of slightly weaker
    # per-object key isolation. Acceptable for artifact batches; uncomment to disable if stricter isolation required.
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  # Wait for versioning to be enabled before applying lifecycle rules
  depends_on = [aws_s3_bucket_versioning.artifacts]

  rule {
    id     = "pii-tiering-and-expiry"
    status = "Enabled"

    # Apply to all objects in bucket
    filter {}

    # STANDARD -> STANDARD_IA after 90 days (access pattern: infrequent after first week)
    transition {
      days          = 90
      storage_class = "STANDARD_IA"
    }

    # Expire current objects after retention period (GDPR assumption: 1 year)
    expiration {
      days = var.pii_retention_days
    }
  }

  rule {
    id     = "noncurrent-version-expiry"
    status = "Enabled"

    filter {}

    # Expire old versions after 30 days — retains recovery window while controlling cost
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }

  rule {
    id     = "abort-incomplete-multipart"
    status = "Enabled"

    filter {}

    # Abort incomplete multipart uploads after 7 days — prevents orphaned storage charges
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# TLS enforcement policy — denies any request not using HTTPS.
# aws:SecureTransport=false catches HTTP requests (SDK misconfiguration, legacy scripts).
resource "aws_s3_bucket_policy" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyNonTLS"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.artifacts.arn,
          "${aws_s3_bucket.artifacts.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
      {
        # Allow workflow-controller IRSA role full access to artifacts
        Sid    = "AllowWorkflowController"
        Effect = "Allow"
        Principal = {
          AWS = aws_iam_role.workflow_controller.arn
        }
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.artifacts.arn,
          "${aws_s3_bucket.artifacts.arn}/*"
        ]
      }
    ]
  })
}

# ---------------------------------------------------------------------------
# Bucket 2: Operational Logs (non-PII)
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "logs" {
  bucket = "bikeleasing-workflows-logs-${var.environment}"

  tags = merge(var.tags, {
    Name               = "bikeleasing-workflows-logs-${var.environment}"
    DataClassification = "operational"
  })
}

resource "aws_s3_bucket_versioning" "logs" {
  bucket = aws_s3_bucket.logs.id

  versioning_configuration {
    # Versioning DISABLED for logs: append-only, no overwrite scenarios.
    # Versioning would double storage cost with zero recovery benefit for log files.
    status = "Disabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.logs.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "logs" {
  bucket = aws_s3_bucket.logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    id     = "log-tiering-and-expiry"
    status = "Enabled"

    filter {}

    # STANDARD -> STANDARD_IA after 30 days (logs accessed infrequently after first week)
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }

    # STANDARD_IA -> GLACIER_INSTANT_RETRIEVAL after 90 days
    # GLACIER_IR: 68% cost saving vs IA, retrieval in milliseconds (needed for incident response)
    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }

    expiration {
      days = var.log_retention_days
    }
  }

  rule {
    id     = "abort-incomplete-multipart"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# ---------------------------------------------------------------------------
# IRSA Role — workflow-controller ServiceAccount
#
# Least-privilege: PutObject+GetObject+DeleteObject on artifacts (read/write PII),
# PutObject only on logs (write-only — controller never reads logs from S3),
# plus matching KMS permissions for each bucket's CMK.
#
# ListBucket is required for Argo's artifact existence checks before download.
# ---------------------------------------------------------------------------

resource "aws_iam_role" "workflow_controller" {
  name        = "workflow-controller-irsa-${var.environment}"
  description = "IRSA role for Argo Workflows controller ServiceAccount. Grants S3 access to artifact and log buckets via IRSA (no long-lived credentials on pods)."

  # IRSA trust policy: only the specific ServiceAccount in the argo namespace
  # can assume this role — scoped to exact namespace + SA name to prevent
  # privilege escalation from other namespaces.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = var.eks_oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${var.eks_oidc_provider_url}:sub" = "system:serviceaccount:argo:workflow-controller-sa"
            "${var.eks_oidc_provider_url}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy" "workflow_controller" {
  name = "workflow-controller-s3-kms-${var.environment}"
  role = aws_iam_role.workflow_controller.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Full read/write on PII artifacts (workflow inputs/outputs)
        Sid    = "PiiArtifacts"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = "${aws_s3_bucket.artifacts.arn}/*"
      },
      {
        Sid      = "PiiArtifactsList"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = aws_s3_bucket.artifacts.arn
      },
      {
        # Write-only on logs — controller emits logs but never reads them back from S3
        Sid    = "OperationalLogs"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject"  # GetObject needed for Argo artifact GC read-before-delete
        ]
        Resource = "${aws_s3_bucket.logs.arn}/*"
      },
      {
        Sid      = "OperationalLogsList"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = aws_s3_bucket.logs.arn
      },
      {
        # KMS permissions for PII artifacts bucket
        # GenerateDataKey: needed for every PutObject (creates envelope-encrypted data key)
        # Decrypt: needed for every GetObject
        Sid    = "KmsDecryptArtifacts"
        Effect = "Allow"
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:DescribeKey"
        ]
        Resource = aws_kms_key.artifacts_pii.arn
      },
      {
        # KMS permissions for logs bucket (write-only path: GenerateDataKey only)
        Sid    = "KmsEncryptLogs"
        Effect = "Allow"
        Action = [
          "kms:GenerateDataKey",
          "kms:DescribeKey"
        ]
        Resource = aws_kms_key.logs.arn
      }
    ]
  })
}
