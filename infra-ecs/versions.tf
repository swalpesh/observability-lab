terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
  }

  # State lives in S3 (Phase 18), not on your Mac
  backend "s3" {
    bucket       = "observability-lab-tfstate-559849759013" # <- YOUR bucket name from Phase 18
    key          = "ecs/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true # a lock file in S3 stops two people applying at once
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "observability-lab"
      Part      = "3-ecs"
      ManagedBy = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  name       = "observability-lab"
  account_id = data.aws_caller_identity.current.account_id
  azs        = slice(data.aws_availability_zones.available.names, 0, 2)
}