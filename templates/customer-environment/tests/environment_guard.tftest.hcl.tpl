# Offline tests with a mocked AWS provider. They prove this directory can only
# ever be the __ENV__ environment, whatever values are passed in.
#   terraform init -backend=false && terraform test

mock_provider "aws" {
  mock_resource "aws_cloudfront_distribution" {
    defaults = {
      arn         = "arn:aws:cloudfront::111122223333:distribution/EXAMPLE1234567"
      domain_name = "d111111abcdef8.cloudfront.net"
    }
  }

  mock_resource "aws_s3_bucket" {
    defaults = {
      arn                         = "arn:aws:s3:::brinovax-example-co-__ENV__-0a1b2c3d"
      bucket_regional_domain_name = "brinovax-example-co-__ENV__-0a1b2c3d.s3.us-east-1.amazonaws.com"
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
  environment              = "__ENV__"
  zone_id                  = "Z0000000000000EXAMPLE"
  domain_name              = "__ENV__.example.com"
  github_oidc_provider_arn = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
  github_oidc_subject      = "repo:example-org/example-site:environment:__ENV__"
}

run "accepts_the___ENV___environment" {
  command = plan

  assert {
    condition     = output.site_url == "https://__ENV__.example.com"
    error_message = "The __ENV__ root must produce the __ENV__ site URL."
  }
}

run "refuses_to_be_run_as___OTHER_ENV__" {
  command = plan

  variables {
    environment         = "__OTHER_ENV__"
    github_oidc_subject = "repo:example-org/example-site:environment:__OTHER_ENV__"
  }

  expect_failures = [var.environment, var.github_oidc_subject]
}

run "refuses_the___OTHER_ENV___deployment_subject" {
  command = plan

  variables {
    github_oidc_subject = "repo:example-org/example-site:environment:__OTHER_ENV__"
  }

  expect_failures = [var.github_oidc_subject]
}
