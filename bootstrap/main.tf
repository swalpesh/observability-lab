# Creates ONE S3 bucket that stores Terraform state for infra-ecs/.
# This folder keeps its own small state file locally (it can't store state
# in a bucket that doesn't exist yet: the classic "chicken and egg").
terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "tfstate" {
  # Bucket names are global across ALL AWS accounts, so we add your account id
  bucket = "observability-lab-tfstate-${data.aws_caller_identity.current.account_id}"

  # Refuse to delete this bucket by accident: it holds Terraform's memory
  lifecycle {
    prevent_destroy = true
  }
}

# Keep every old version of the state file, so a mistake can be undone
resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket                  = aws_s3_bucket.tfstate.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket" {
  value = aws_s3_bucket.tfstate.bucket
}