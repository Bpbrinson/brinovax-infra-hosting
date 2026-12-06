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
  target = aws_iam_role.deploy
  values = {
    id  = "brinovax-example-co-dev-deploy"
    arn = "arn:aws:iam::111122223333:role/brinovax-example-co-dev-deploy"
  }
}
override_resource { target = aws_iam_role_policy.deploy }

variables {
  role_name                   = "brinovax-example-co-dev-deploy"
  oidc_provider_arn           = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
  github_subject              = "repo:example-org/example-site:environment:dev"
  bucket_arn                  = "arn:aws:s3:::brinovax-example-co-dev-0a1b2c3d"
  cloudfront_distribution_arn = "arn:aws:cloudfront::111122223333:distribution/EXAMPLE1234567"
}

run "trust_policy_pins_one_subject_and_the_sts_audience" {
  command = apply

  assert {
    condition     = length(jsondecode(data.aws_iam_policy_document.github_trust.json).Statement) == 1
    error_message = "The trust policy must have exactly one statement."
  }

  assert {
    condition     = jsondecode(data.aws_iam_policy_document.github_trust.json).Statement[0].Action == "sts:AssumeRoleWithWebIdentity"
    error_message = "The only trusted action must be sts:AssumeRoleWithWebIdentity."
  }

  assert {
    condition     = jsondecode(data.aws_iam_policy_document.github_trust.json).Statement[0].Principal.Federated == var.oidc_provider_arn
    error_message = "The only trusted principal must be the GitHub OIDC provider."
  }

  assert {
    condition     = jsondecode(data.aws_iam_policy_document.github_trust.json).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == var.github_subject
    error_message = "The subject must be matched exactly (StringEquals), not by pattern."
  }

  assert {
    condition     = jsondecode(data.aws_iam_policy_document.github_trust.json).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    error_message = "The audience must be pinned to sts.amazonaws.com."
  }
}

run "permissions_reach_only_this_bucket_and_distribution" {
  command = apply

  assert {
    condition = alltrue(flatten([
      for s in jsondecode(data.aws_iam_policy_document.deploy_permissions.json).Statement : [
        for r in flatten([s.Resource]) :
        r == var.bucket_arn || r == "${var.bucket_arn}/*" || r == var.cloudfront_distribution_arn
      ]
    ]))
    error_message = "Every statement must name this bucket or this distribution. No wildcards, no other resources."
  }

  assert {
    condition = alltrue(flatten([
      for s in jsondecode(data.aws_iam_policy_document.deploy_permissions.json).Statement : [
        for a in flatten([s.Action]) :
        contains(["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject", "cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"], a)
      ]
    ]))
    error_message = "The role may only list, read, write and delete objects and manage invalidations. No IAM, no bucket configuration, no wildcard actions."
  }

  assert {
    condition     = alltrue([for s in jsondecode(data.aws_iam_policy_document.deploy_permissions.json).Statement : s.Effect == "Allow"])
    error_message = "Unexpected statement effect."
  }
}

run "delete_permission_is_off_by_default" {
  command = apply

  assert {
    condition = !anytrue(flatten([
      for s in jsondecode(data.aws_iam_policy_document.deploy_permissions.json).Statement :
      [for a in flatten([s.Action]) : a == "s3:DeleteObject"]
    ]))
    error_message = "s3:DeleteObject must not be granted unless allow_delete_objects is true."
  }
}

run "delete_permission_is_granted_when_requested" {
  command = apply

  variables {
    allow_delete_objects = true
  }

  assert {
    condition = anytrue(flatten([
      for s in jsondecode(data.aws_iam_policy_document.deploy_permissions.json).Statement :
      [for a in flatten([s.Action]) : a == "s3:DeleteObject"]
    ]))
    error_message = "s3:DeleteObject must be granted when allow_delete_objects is true."
  }
}

run "rejects_wildcard_subject" {
  command = plan

  variables {
    github_subject = "repo:example-org/*"
  }

  expect_failures = [var.github_subject]
}

run "rejects_bucket_arn_with_object_path" {
  command = plan

  variables {
    bucket_arn = "arn:aws:s3:::some-bucket/*"
  }

  expect_failures = [var.bucket_arn]
}

run "rejects_a_non_github_oidc_provider" {
  command = plan

  variables {
    oidc_provider_arn = "arn:aws:iam::111122223333:oidc-provider/example.com"
  }

  expect_failures = [var.oidc_provider_arn]
}
