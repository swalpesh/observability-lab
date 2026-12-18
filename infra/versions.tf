terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
  }
}

# Which cloud, and which region, Terraform talks to
provider "aws" {
  region = var.aws_region

  # Every resource gets these tags, so you can find them in the AWS console
  default_tags {
    tags = {
      Project   = "observability-lab"
      ManagedBy = "terraform"
    }
  }
}