data "aws_caller_identity" "current" {}

# A role the EC2 server "wears", so it can use AWS without any stored keys
resource "aws_iam_role" "server" {
  name = "observability-lab-server"

  # Who may wear this role: only EC2 servers
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# AWS's ready-made policy for Session Manager (shell access without SSH)
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.server.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Our own policy: read ONLY the secrets under /observability-lab/
resource "aws_iam_role_policy" "read_secrets" {
  name = "read-observability-lab-secrets"
  role = aws_iam_role.server.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "ssm:GetParameter"
      Resource = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/observability-lab/*"
    }]
  })
}

# EC2 attaches roles through an "instance profile" wrapper
resource "aws_iam_instance_profile" "server" {
  name = "observability-lab-server"
  role = aws_iam_role.server.name
}