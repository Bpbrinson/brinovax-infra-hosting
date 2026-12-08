# Offline tests with a mocked AWS provider: no account or credentials needed.
#   terraform init -backend=false && terraform test

mock_provider "aws" {
  # The mock would otherwise invent a random string for the distribution ARN,
  # which the bucket and role modules correctly reject as not being an ARN.
  mock_resource "aws_cloudfront_distribution" {
    defaults = {
      arn         = "arn:aws:cloudfront::111122223333:distribution/EXAMPLE1234567"
      domain_name = "d111111abcdef8.cloudfront.net"
    }
  }

  mock_resource "aws_s3_bucket" {
    defaults = {
      arn                         = "arn:aws:s3:::brinovax-example-co-dev-0a1b2c3d"
      bucket_regional_domain_name = "brinovax-example-co-dev-0a1b2c3d.s3.us-east-1.amazonaws.com"
    }
  }

  # The real provider knows a certificate's DNS validation record at plan
  # time. The mock does not, so supply one.
  mock_resource "aws_acm_certificate" {
    override_during = plan

    defaults = {
      arn = "arn:aws:acm:us-east-1:111122223333:certificate/00000000-0000-0000-0000-000000000000"
      domain_validation_options = [{
        domain_name           = "validation.example.com"
        resource_record_name  = "_abc123.validation.example.com."
        resource_record_type  = "CNAME"
        resource_record_value = "_def456.acm-validations.aws."
      }]
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

variables {
  customer_name            = "example-co"
  environment              = "dev"
  domain_name              = "dev.www.example.com"
  hosted_zone_id           = "Z0000000000000EXAMPLE"
  github_oidc_provider_arn = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
  github_oidc_subject      = "repo:example-org/example-site:environment:dev"
}

run "names_and_outputs_follow_the_platform_convention" {
  command = plan

  assert {
    condition     = output.deploy_role_name == "brinovax-example-co-dev-deploy"
    error_message = "Deploy role must be named brinovax-<customer>-<environment>-deploy."
  }

  assert {
    condition     = output.site_url == "https://dev.www.example.com"
    error_message = "site_url must be the custom domain over HTTPS."
  }
}

# The environment boundary: a dev environment must not be able to trust the
# production GitHub environment, and the reverse.
run "dev_environment_rejects_the_prod_subject" {
  command = plan

  variables {
    github_oidc_subject = "repo:example-org/example-site:environment:prod"
  }

  expect_failures = [var.github_oidc_subject]
}

run "prod_environment_rejects_the_dev_subject" {
  command = plan

  variables {
    environment = "prod"
  }

  expect_failures = [var.github_oidc_subject]
}

run "rejects_a_branch_based_subject" {
  command = plan

  variables {
    github_oidc_subject = "repo:example-org/example-site:ref:refs/heads/main"
  }

  expect_failures = [var.github_oidc_subject]
}
