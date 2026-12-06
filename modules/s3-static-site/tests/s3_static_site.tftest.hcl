# Offline tests: no AWS account or credentials needed.
#   terraform init -backend=false && terraform test

# The real AWS provider with placeholder credentials. Nothing here reaches AWS:
# every AWS resource is overridden below, and aws_iam_policy_document is
# rendered locally by the provider, which is what lets the tests read the
# actual policy JSON.
provider "aws" {
  region                      = "us-east-1"
  access_key                  = "offline"
  secret_key                  = "offline"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
  skip_region_validation      = true
}

override_resource {
  target = aws_s3_bucket.customer_bucket
  values = {
    id  = "brinovax-example-co-dev-0a1b2c3d"
    arn = "arn:aws:s3:::brinovax-example-co-dev-0a1b2c3d"
  }
}
override_resource { target = aws_s3_bucket_public_access_block.customer_bucket_block }
override_resource { target = aws_s3_bucket_ownership_controls.customer_bucket_ownership }
override_resource { target = aws_s3_bucket_versioning.customer_bucket_versioning }
override_resource { target = aws_s3_bucket_server_side_encryption_configuration.customer_bucket_encryption }
override_resource { target = aws_s3_bucket_lifecycle_configuration.customer_bucket_lifecycle }
override_resource { target = aws_s3_bucket_policy.customer_s3_bucket_policy_attachment }

variables {
  customer_name                    = "example-co"
  environment                      = "dev"
  customer_cloudfront_distribution = "arn:aws:cloudfront::111122223333:distribution/EXAMPLE1234567"
}

run "bucket_is_private_encrypted_and_versioned" {
  command = apply

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.customer_bucket_block.block_public_acls,
      aws_s3_bucket_public_access_block.customer_bucket_block.block_public_policy,
      aws_s3_bucket_public_access_block.customer_bucket_block.ignore_public_acls,
      aws_s3_bucket_public_access_block.customer_bucket_block.restrict_public_buckets,
    ])
    error_message = "All four Block Public Access settings must be on."
  }

  assert {
    condition     = aws_s3_bucket_versioning.customer_bucket_versioning.versioning_configuration[0].status == "Enabled"
    error_message = "Versioning must be enabled."
  }

  assert {
    condition     = one(aws_s3_bucket_server_side_encryption_configuration.customer_bucket_encryption.rule).apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
    error_message = "Default encryption must be SSE-S3 (AES256)."
  }

  assert {
    condition     = aws_s3_bucket_ownership_controls.customer_bucket_ownership.rule[0].object_ownership == "BucketOwnerEnforced"
    error_message = "ACLs must be disabled (BucketOwnerEnforced)."
  }

  assert {
    condition     = aws_s3_bucket_lifecycle_configuration.customer_bucket_lifecycle.rule[0].noncurrent_version_expiration[0].noncurrent_days == 30
    error_message = "Old versions must expire after the default 30 days."
  }
}

run "bucket_policy_allows_only_one_distribution_and_denies_http" {
  command = apply

  assert {
    condition     = length(jsondecode(data.aws_iam_policy_document.customer_bucket_policy.json).Statement) == 2
    error_message = "The bucket policy must have exactly two statements."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(data.aws_iam_policy_document.customer_bucket_policy.json).Statement :
      s.Sid == "DenyInsecureTransport" && s.Effect == "Deny" && s.Action == "s3:*" && s.Principal == "*" && s.Condition.Bool["aws:SecureTransport"] == "false"
    ])
    error_message = "The policy must deny every S3 action over plain HTTP, for every principal."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(data.aws_iam_policy_document.customer_bucket_policy.json).Statement :
      s.Sid == "AllowCloudFrontAccess" && s.Effect == "Allow" && s.Action == "s3:GetObject" && s.Principal.Service == "cloudfront.amazonaws.com" && s.Condition.StringEquals["AWS:SourceArn"] == var.customer_cloudfront_distribution && s.Resource == "arn:aws:s3:::brinovax-example-co-dev-0a1b2c3d/*"
    ])
    error_message = "Reads must be limited to s3:GetObject by CloudFront on behalf of the one given distribution."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(data.aws_iam_policy_document.customer_bucket_policy.json).Statement :
      s.Effect == "Deny" || s.Principal != "*"
    ])
    error_message = "No Allow statement may use a wildcard principal."
  }
}

run "no_distribution_means_no_read_access_at_all" {
  command = apply

  variables {
    customer_cloudfront_distribution = null
  }

  assert {
    condition     = length(jsondecode(data.aws_iam_policy_document.customer_bucket_policy.json).Statement) == 1
    error_message = "Without a distribution the policy must contain only the HTTPS deny."
  }
}

run "rejects_unknown_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  expect_failures = [var.environment]
}

run "rejects_customer_name_that_is_not_a_valid_bucket_label" {
  command = plan

  variables {
    customer_name = "Example Co"
  }

  expect_failures = [var.customer_name]
}

run "rejects_a_distribution_value_that_is_not_an_arn" {
  command = plan

  variables {
    customer_cloudfront_distribution = "E1234567890"
  }

  expect_failures = [var.customer_cloudfront_distribution]
}

run "rejects_zero_day_version_retention" {
  command = plan

  variables {
    noncurrent_version_retention_days = 0
  }

  expect_failures = [var.noncurrent_version_retention_days]
}
