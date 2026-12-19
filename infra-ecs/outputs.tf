output "grafana_url" {
  description = "Open this in your browser"
  value       = "http://${aws_lb.this.dns_name}"
}

output "ecr_registry" {
  value = "${local.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com"
}

output "cluster_name" {
  value = aws_ecs_cluster.this.name
}

output "service_name" {
  value = aws_ecs_service.this.name
}

output "metrics_bucket" {
  value = aws_s3_bucket.metrics.bucket
}

output "logs_bucket" {
  value = aws_s3_bucket.logs.bucket
}