resource "random_id" "bucket_suffix" {
  byte_length = 4
}

resource "aws_s3_bucket" "customer_bucket" {
  bucket = "brinovax-${var.customer_name}-${var.environment}-${random_id.bucket_suffix.hex}"

  # Stops a Terraform plan from destroying the bucket. It does not stop a
  # deletion made in the console or CLI; that needs IAM.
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

# ACLs disabled: the bucket owner owns every object and access is decided by
# policies only. This is the default for new buckets; declaring it means a
# later change shows up as drift.
resource "aws_s3_bucket_ownership_controls" "customer_bucket_ownership" {
  bucket = aws_s3_bucket.customer_bucket.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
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

# Every deployment re-uploads the site, so old versions pile up. Keep them long
# enough to roll back, then expire them so storage cost stays flat.
resource "aws_s3_bucket_lifecycle_configuration" "customer_bucket_lifecycle" {
  bucket = aws_s3_bucket.customer_bucket.id

  # Noncurrent-version rules only make sense once versioning is on
  depends_on = [aws_s3_bucket_versioning.customer_bucket_versioning]

  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_version_retention_days
    }

    # Remove the delete marker left behind once every version of a deleted
    # file has expired
    expiration {
      expired_object_delete_marker = true
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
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

  # On a brand-new bucket, S3 can reject a policy that arrives while Block
  # Public Access is still being applied. Create them in order.
  depends_on = [aws_s3_bucket_public_access_block.customer_bucket_block]
}
