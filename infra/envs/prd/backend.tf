terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }

  # Each environment uses its own S3 backend in its own AWS account.
  # This provides blast radius isolation: a botched prd plan cannot corrupt
  # dev/stg state, and dev/stg credentials cannot access prd state.
  backend "s3" {
    bucket         = "bikeleasing-terraform-state-prd"
    key            = "workflow-platform/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "terraform-locks-prd"  # DynamoDB table for state locking (prevents concurrent applies)
    encrypt        = true                   # Server-side encryption of state file at rest in S3
  }
}

provider "aws" {
  region = "eu-central-1"

  # prd account assumes a role with least-privilege for Terraform operations
  assume_role {
    role_arn = "arn:aws:iam::ACCOUNT_ID_PRD:role/terraform-workflow-platform-prd"
  }

  default_tags {
    tags = {
      ManagedBy   = "terraform"
      Environment = "prd"
      Project     = "workflow-platform"
      Owner       = "platform-team"
    }
  }
}
