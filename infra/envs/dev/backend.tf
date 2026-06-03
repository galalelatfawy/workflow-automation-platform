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

  # dev has its own S3 backend in the dev AWS account.
  # Dev credentials cannot read prd state; prd apply cannot corrupt dev state.
  backend "s3" {
    bucket         = "bikeleasing-terraform-state-dev"
    key            = "workflow-platform/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "terraform-locks-dev"
    encrypt        = true
  }
}

provider "aws" {
  region = "eu-central-1"

  assume_role {
    role_arn = "arn:aws:iam::ACCOUNT_ID_DEV:role/terraform-workflow-platform-dev"
  }

  default_tags {
    tags = {
      ManagedBy   = "terraform"
      Environment = "dev"
      Project     = "workflow-platform"
      Owner       = "platform-team"
    }
  }
}
