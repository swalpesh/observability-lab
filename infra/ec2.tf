# Latest Amazon Linux 2023 image, looked up from AWS's public parameter
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "server" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.server.id]
  iam_instance_profile   = aws_iam_instance_profile.server.name

  # Startup script, run once on first boot (see user_data.sh.tftpl)
  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    repo_url = "https://github.com/${var.github_repo}.git"
    region   = var.aws_region
  })
  user_data_replace_on_change = true # a changed script = a fresh server

  root_block_device {
    volume_size = 30 # GB
    volume_type = "gp3"
    encrypted   = true
  }

  # Require IMDSv2, the safer way for software on the server to get its role's credentials
  metadata_options {
    http_tokens = "required"
  }

  # Don't replace the server just because AWS published a newer image
  lifecycle {
    ignore_changes = [ami]
  }

  tags = { Name = "observability-lab-server" }
}