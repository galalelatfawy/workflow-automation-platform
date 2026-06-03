# ---------------------------------------------------------------------------
# Remote state data sources
#
# Shared infrastructure (VPC, EKS) is managed by separate Terraform roots.
# We read their outputs here rather than hard-coding IDs, so changes to the
# networking or EKS layer automatically propagate to this module on next plan.
# ---------------------------------------------------------------------------

data "terraform_remote_state" "networking" {
  backend = "s3"
  config = {
    bucket = "bikeleasing-terraform-state-prd"
    key    = "networking/terraform.tfstate"
    region = "eu-central-1"
  }
}

data "terraform_remote_state" "eks" {
  backend = "s3"
  config = {
    bucket = "bikeleasing-terraform-state-prd"
    key    = "eks/terraform.tfstate"
    region = "eu-central-1"
  }
}

# ---------------------------------------------------------------------------
# Locals — common tags
# ---------------------------------------------------------------------------

locals {
  common_tags = {
    Environment    = "prd"
    Project        = "workflow-platform"
    ManagedBy      = "terraform"
    Owner          = "platform-team"
    CostCenter     = "platform"
    DataClassification = "mixed"  # Both PII (artifacts) and operational (logs)
  }
}

# ---------------------------------------------------------------------------
# Module call
# ---------------------------------------------------------------------------

module "workflow_platform" {
  source = "../../modules/workflow-platform"

  environment        = "prd"
  vpc_id             = data.terraform_remote_state.networking.outputs.vpc_id
  private_subnet_ids = data.terraform_remote_state.networking.outputs.private_subnet_ids
  eks_node_sg_id     = data.terraform_remote_state.eks.outputs.node_security_group_id

  eks_oidc_provider_arn = data.terraform_remote_state.eks.outputs.oidc_provider_arn
  eks_oidc_provider_url = data.terraform_remote_state.eks.outputs.oidc_provider_url

  rds_instance_class   = var.rds_instance_class
  rds_multi_az         = var.rds_multi_az
  rds_backup_retention = var.rds_backup_retention

  redis_node_type     = var.redis_node_type
  redis_num_replicas  = var.redis_num_replicas

  pii_retention_days = var.pii_retention_days
  log_retention_days = var.log_retention_days

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Pass-through variables (defined here for env-level override)
# ---------------------------------------------------------------------------

variable "rds_instance_class"   { type = string }
variable "rds_multi_az"         { type = bool }
variable "rds_backup_retention" { type = number }
variable "redis_node_type"      { type = string }
variable "redis_num_replicas"   { type = number }
variable "pii_retention_days"   { type = number }
variable "log_retention_days"   { type = number }
