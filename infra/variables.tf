variable "aws_region" {
  description = "AWS region to build in"
  type        = string
  default     = "us-east-1"
}

variable "my_ip" {
  description = "Your public IP with /32 at the end, e.g. 203.0.113.10/32. Only this address can open Grafana."
  type        = string

  validation {
    condition     = can(cidrhost(var.my_ip, 0))
    error_message = "my_ip must look like 203.0.113.10/32"
  }
}

variable "github_repo" {
  description = "Your GitHub repository as owner/name, e.g. swalpesh/observability-lab"
  type        = string
}

variable "instance_type" {
  description = "Server size. t3.medium = 2 CPUs, 4 GB memory"
  type        = string
  default     = "t3.medium"
}