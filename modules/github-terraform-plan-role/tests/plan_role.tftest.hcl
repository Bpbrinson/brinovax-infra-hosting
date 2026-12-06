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
  target = aws_iam_role.plan
  values = {
    id  = "brinovax-terraform-plan"
    arn = "arn:aws:iam::111122223333:role/brinovax-terraform-plan"
  }
}
override_resource { target = aws_iam_role_policy.plan }

variables {
  role_name         = "brinovax-terraform-plan"
  oidc_provider_arn = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
  github_subject    = "repo:example-org/example-infra:environment:terraform-plan"
  state_bucket_arn  = "arn:aws:s3:::example-terraform-state-0000"
}

run "plan_role_cannot_change_infrastructure" {
  command = apply

  # Every action is a read, except writing and deleting the lock file.
  assert {
    condition = alltrue(flatten([
      for s in jsondecode(data.aws_iam_policy_document.plan_permissions.json).Statement : [
        for a in flatten([s.Action]) :
        s.Sid == "HoldStateLock" || can(regex("^[a-z0-9]+:(Get|List|Describe)", a))
      ]
    ]))
    error_message = "Outside the lock statement, the plan role may only hold Get, List and Describe actions."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(data.aws_iam_policy_document.plan_permissions.json).Statement :
      s.Sid != "HoldStateLock" || s.Resource == "${var.state_bucket_arn}/*.tflock"
    ])
    error_message = "Write access must be limited to *.tflock lock files in the state bucket."
  }

  # Object reads are limited to the state bucket; site content stays unreadable.
  assert {
    condition = alltrue([
      for s in jsondecode(data.aws_iam_policy_document.plan_permissions.json).Statement :
      !contains(flatten([s.Action]), "s3:GetObject") || s.Resource == "${var.state_bucket_arn}/*"
    ])
    error_message = "s3:GetObject must be granted on the state bucket only."
  }

  assert {
    condition     = jsondecode(data.aws_iam_policy_document.github_trust.json).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == var.github_subject
    error_message = "The subject must be matched exactly."
  }
}

run "rejects_wildcard_subject" {
  command = plan

  variables {
    github_subject = "repo:example-org/example-infra:*"
  }

  expect_failures = [var.github_subject]
}
