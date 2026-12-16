terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # State lives in S3 (created by ./bootstrap). Bucket and region come from
  # backend.hcl:  terraform init -backend-config=backend.hcl
  # use_lockfile = S3-native locking, so two applies can't run at once.
  backend "s3" {
    key          = "ticket-booking/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
    }
  }
}
