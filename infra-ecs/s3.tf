# Long-term history. Compute can be destroyed; these buckets keep the data.
resource "aws_s3_bucket" "metrics" {
  bucket        = "${local.name}-metrics-${local.account_id}" # Thanos uploads Prometheus blocks here
  force_destroy = true                                        # let terraform destroy empty it
}

resource "aws_s3_bucket" "logs" {
  bucket        = "${local.name}-logs-${local.account_id}" # Loki stores log chunks here
  force_destroy = true
}

locals {
  data_buckets = {
    metrics = aws_s3_bucket.metrics
    logs    = aws_s3_bucket.logs
  }
}

resource "aws_s3_bucket_public_access_block" "data" {
  for_each = local.data_buckets

  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  for_each = local.data_buckets

  bucket = each.value.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Delete metric blocks older than 90 days (Loki deletes its own logs after 30)
resource "aws_s3_bucket_lifecycle_configuration" "metrics" {
  bucket = aws_s3_bucket.metrics.id

  rule {
    id     = "expire-old-blocks"
    status = "Enabled"
    filter {}

    expiration {
      days = 90
    }
  }
}