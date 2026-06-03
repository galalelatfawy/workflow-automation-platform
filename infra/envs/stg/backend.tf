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

  backend "s3" {
    bucket         = "bikeleasing-terraform-state-stg"
    key            = "workflow-platform/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "terraform-locks-stg"
    encrypt        = true
  }
}

provider "aws" {
  region = "eu-central-1"

  assume_role {
    role_arn = "arn:aws:iam::ACCOUNT_ID_STG:role/terraform-workflow-platform-stg"
  }

  default_tags {
    tags = {
      ManagedBy   = "terraform"
      Environment = "stg"
      Project     = "workflow-platform"
      Owner       = "platform-team"
    }
  }
}
