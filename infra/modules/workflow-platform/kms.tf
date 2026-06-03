# ---------------------------------------------------------------------------
# KMS Customer Managed Keys (CMKs)
#
# Three separate CMKs — one per data classification boundary:
#   1. RDS  — workflow archive (operational, contains execution metadata)
#   2. S3 artifacts (PII) — workflow inputs/outputs; GDPR + ISO 27001 scope
#   3. S3 logs (operational) — executor logs, access logs; non-PII
#
# Separate keys allow independent key policies (different IAM principals),
# independent audit trails in CloudTrail, and independent rotation schedules.
# A single shared CMK would make it impossible to grant read-only log access
# without also granting access to PII artifacts.
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# ---------------------------------------------------------------------------
# CMK 1: RDS PostgreSQL
# ---------------------------------------------------------------------------

resource "aws_kms_key" "rds" {
  description             = "CMK for RDS workflow archive (${var.environment}). Encrypts all RDS storage, snapshots, and read replicas."
  enable_key_rotation     = true  # Annual automatic rotation; old key versions retained for decryption
  deletion_window_in_days = 30    # 30-day safety window before permanent deletion (cannot be shortened below 7)

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Root account always retains key administration capability — prevents accidental lockout
        Sid    = "Enable IAM Root Administration"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        # KMS admins (platform team) can manage but not use the key for data operations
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
        # RDS service needs GenerateDataKey to encrypt storage; workflow-controller needs Decrypt for reads
        Sid    = "AllowRDSAndWorkflowController"
        Effect = "Allow"
        Principal = {
          AWS = [
            "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/workflow-controller-irsa-${var.environment}",
          ]
          Service = "rds.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:DescribeKey",
          "kms:CreateGrant"  # Required for RDS to create grants on behalf of the instance
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "workflow-rds-${var.environment}"
    DataClassification = "operational"
  })
}

resource "aws_kms_alias" "rds" {
  name          = "alias/workflow-rds-${var.environment}"
  target_key_id = aws_kms_key.rds.key_id
}

# ---------------------------------------------------------------------------
# CMK 2: S3 Artifacts (PII data)
#
# Tightest key policy: only workflow-controller IRSA role can decrypt.
# This enforces that PII artifacts can only be read by the workflow execution
# engine — not by general-purpose roles or direct S3 console access.
# ---------------------------------------------------------------------------

resource "aws_kms_key" "artifacts_pii" {
  description             = "CMK for S3 PII artifacts (${var.environment}). GDPR scope: only workflow-controller IRSA may decrypt. Annual rotation for ISO 27001 compliance."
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
        # Only workflow-controller IRSA can read/write PII artifacts.
        # S3 service also needs GenerateDataKey to write encrypted objects.
        Sid    = "AllowWorkflowControllerOnly"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/workflow-controller-irsa-${var.environment}"
          Service = "s3.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:DescribeKey"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "workflow-artifacts-pii-${var.environment}"
    DataClassification = "pii"
    GDPRScope = "true"
  })
}

resource "aws_kms_alias" "artifacts_pii" {
  name          = "alias/workflow-artifacts-pii-${var.environment}"
  target_key_id = aws_kms_key.artifacts_pii.key_id
}

# ---------------------------------------------------------------------------
# CMK 3: S3 Logs (operational, non-PII)
#
# Broader read access than PII key — SRE/platform team can read logs
# directly for debugging without needing full workflow-controller IRSA role.
# ---------------------------------------------------------------------------

resource "aws_kms_key" "logs" {
  description             = "CMK for S3 operational logs (${var.environment}). Non-PII. Broader read access for SRE debugging. Annual rotation."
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
        # Workflow controller writes logs; SRE role reads logs for debugging
        Sid    = "AllowWorkflowControllerAndSRE"
        Effect = "Allow"
        Principal = {
          AWS = [
            "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/workflow-controller-irsa-${var.environment}",
            "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/sre-readonly"
          ]
          Service = "s3.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:DescribeKey"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "workflow-logs-${var.environment}"
    DataClassification = "operational"
  })
}

resource "aws_kms_alias" "logs" {
  name          = "alias/workflow-logs-${var.environment}"
  target_key_id = aws_kms_key.logs.key_id
}
