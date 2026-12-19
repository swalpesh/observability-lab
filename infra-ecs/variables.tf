variable "aws_region" {
  description = "AWS region to build in"
  type        = string
  default     = "us-east-1"
}

variable "my_ip" {
  description = "Your public IP with /32, e.g. 203.0.113.10/32. Only this address can open Grafana."
  type        = string

  validation {
    condition     = can(cidrhost(var.my_ip, 0))
    error_message = "my_ip must look like 203.0.113.10/32"
  }
}

variable "github_repo" {
  description = "owner/name, e.g. swalpesh/observability-lab"
  type        = string
}

variable "github_repo_with_ids" {
  description = "The same repo in GitHub's ID format from the OIDC token, e.g. swalpesh@57957099/observability-lab@1469236311"
  type        = string
}

variable "desired_count" {
  description = "1 = running, 0 = stopped (S3 data and everything else kept)"
  type        = number
  default     = 1
}

variable "image_tag" {
  description = "Tag of your images in ECR"
  type        = string
  default     = "latest"
}