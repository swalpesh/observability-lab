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