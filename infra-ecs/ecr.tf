# One private image registry per image you build
locals {
  images = toset(["orders-api", "prometheus", "alertmanager", "blackbox", "loki", "grafana"])
}

resource "aws_ecr_repository" "this" {
  for_each = local.images

  name                 = "${local.name}-${each.key}"
  image_tag_mutability = "MUTABLE" # "latest" gets overwritten on every deploy
  force_delete         = true      # let terraform destroy delete it with images inside

  image_scanning_configuration {
    scan_on_push = true # check every pushed image for known vulnerabilities
  }
}

# Keep only the 10 newest images per repository
resource "aws_ecr_lifecycle_policy" "this" {
  for_each = aws_ecr_repository.this

  repository = each.value.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the 10 most recent images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}