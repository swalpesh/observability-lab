output "grafana_url" {
  description = "Open this in your browser"
  value       = "http://${aws_instance.server.public_ip}:3000"
}

output "instance_id" {
  description = "The server's ID (used by Session Manager and the deploy workflow)"
  value       = aws_instance.server.id
}

output "connect_command" {
  description = "Open a shell on the server"
  value       = "aws ssm start-session --target ${aws_instance.server.id} --region ${var.aws_region}"
}

output "github_deploy_role_arn" {
  description = "Give this to GitHub Actions (Phase 16)"
  value       = aws_iam_role.github_deploy.arn
}