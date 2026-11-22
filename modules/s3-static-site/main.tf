resource "random_id" "bucket_suffix" {
  byte_length = 4
}

resource "aws_s3_bucket" "customer_bucket" {
  bucket = "brinovax-${var.customer_name}-${var.environment}-${random_id.bucket_suffix.hex}"

  lifecycle {
    prevent_destroy = true
  }

  tags = merge(var.tags, {
    Customer    = var.customer_name
    Environment = var.environment
  })
}

resource "aws_s3_bucket_public_access_block" "customer_bucket_block" {
  bucket = aws_s3_bucket.customer_bucket.id

  restrict_public_buckets = true
  ignore_public_acls      = true
  block_public_acls       = true
  block_public_policy     = true
}

resource "aws_s3_bucket_versioning" "customer_bucket_versioning" {
  bucket = aws_s3_bucket.customer_bucket.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "customer_bucket_encryption" {
  bucket = aws_s3_bucket.customer_bucket.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

data "aws_iam_policy_document" "customer_bucket_policy" {

  # Always deny requests that do not use HTTPS
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    resources = [
      aws_s3_bucket.customer_bucket.arn,
      "${aws_s3_bucket.customer_bucket.arn}/*"
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  # Only add this statement when a CloudFront ARN is provided
  dynamic "statement" {
    for_each = var.customer_cloudfront_distribution != null ? [var.customer_cloudfront_distribution] : []

    content {
      sid     = "AllowCloudFrontAccess"
      effect  = "Allow"
      actions = ["s3:GetObject"]

      principals {
        type        = "Service"
        identifiers = ["cloudfront.amazonaws.com"]
      }

      resources = [
        "${aws_s3_bucket.customer_bucket.arn}/*"
      ]

      condition {
        test     = "StringEquals"
        variable = "AWS:SourceArn"
        values   = [statement.value]
      }
    }
  }
}


resource "aws_s3_bucket_policy" "customer_s3_bucket_policy_attachment" {
  bucket = aws_s3_bucket.customer_bucket.id

  policy = data.aws_iam_policy_document.customer_bucket_policy.json
}