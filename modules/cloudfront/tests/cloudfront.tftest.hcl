# Offline tests with a mocked AWS provider: no account or credentials needed.
#   terraform init -backend=false && terraform test

mock_provider "aws" {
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
}

# Every run stops at `plan`: these tests check configuration, not behaviour.

variables {
  customer_name               = "example-co"
  environment                 = "prod"
  bucket_regional_domain_name = "brinovax-example-co-prod-0a1b2c3d.s3.us-east-1.amazonaws.com"
  domain_name                 = "www.example.com"
  hosted_zone_id              = "Z0000000000000EXAMPLE"
}

run "viewers_are_forced_onto_https_with_modern_tls" {
  command = plan

  assert {
    condition     = aws_cloudfront_distribution.site_distribution.default_cache_behavior[0].viewer_protocol_policy == "redirect-to-https"
    error_message = "HTTP must be redirected to HTTPS."
  }

  assert {
    condition     = aws_cloudfront_distribution.site_distribution.viewer_certificate[0].minimum_protocol_version == "TLSv1.2_2021"
    error_message = "With a custom domain the minimum protocol must be TLSv1.2_2021."
  }

  assert {
    condition     = aws_cloudfront_distribution.site_distribution.viewer_certificate[0].ssl_support_method == "sni-only"
    error_message = "SNI must be used, not a dedicated IP."
  }

  assert {
    condition     = toset(aws_cloudfront_distribution.site_distribution.default_cache_behavior[0].allowed_methods) == toset(["GET", "HEAD"])
    error_message = "A static site must only accept GET and HEAD."
  }
}

run "origin_requests_are_always_signed" {
  command = plan

  assert {
    condition     = aws_cloudfront_origin_access_control.site_oac.signing_behavior == "always" && aws_cloudfront_origin_access_control.site_oac.signing_protocol == "sigv4"
    error_message = "Origin Access Control must always sign with SigV4."
  }

  assert {
    condition     = aws_cloudfront_origin_access_control.site_oac.origin_access_control_origin_type == "s3"
    error_message = "The OAC must be an S3 origin access control."
  }
}

run "custom_domain_creates_certificate_and_both_alias_records" {
  command = plan

  assert {
    condition     = length(aws_acm_certificate.site_certificate) == 1 && aws_acm_certificate.site_certificate[0].validation_method == "DNS"
    error_message = "A DNS-validated certificate must be requested for the custom domain."
  }

  assert {
    condition     = toset(keys(aws_route53_record.site_alias)) == toset(["A", "AAAA"])
    error_message = "Both an A and an AAAA alias record must be created."
  }

  assert {
    condition     = aws_cloudfront_distribution.site_distribution.aliases == toset(["www.example.com"])
    error_message = "The distribution must answer for the custom domain."
  }

  assert {
    condition     = output.site_hostname == "www.example.com"
    error_message = "site_hostname must be the custom domain when one is set."
  }
}

run "missing_pages_return_the_error_page_with_404" {
  command = plan

  assert {
    condition     = length(aws_cloudfront_distribution.site_distribution.custom_error_response) == 2
    error_message = "403 and 404 from the origin must both be mapped."
  }

  assert {
    condition = alltrue([
      for r in aws_cloudfront_distribution.site_distribution.custom_error_response :
      r.response_code == 404 && r.response_page_path == "/error.html"
    ])
    error_message = "Origin errors must be served as /error.html with a 404 status."
  }
}

run "no_domain_means_no_certificate_and_no_dns" {
  command = plan

  variables {
    domain_name    = null
    hosted_zone_id = null
  }

  assert {
    condition     = length(aws_acm_certificate.site_certificate) == 0 && length(aws_route53_record.site_alias) == 0
    error_message = "Without a domain, no certificate or DNS record may be created."
  }

  assert {
    condition     = aws_cloudfront_distribution.site_distribution.viewer_certificate[0].cloudfront_default_certificate == true
    error_message = "Without a domain the default CloudFront certificate must be used."
  }
}

run "error_page_mapping_can_be_turned_off" {
  command = plan

  variables {
    error_document_path = null
  }

  assert {
    condition     = length(aws_cloudfront_distribution.site_distribution.custom_error_response) == 0
    error_message = "A null error_document_path must remove the error mappings."
  }
}

run "rejects_domain_without_hosted_zone" {
  command = plan

  variables {
    hosted_zone_id = null
  }

  expect_failures = [var.hosted_zone_id]
}

run "rejects_domain_with_scheme" {
  command = plan

  variables {
    domain_name = "https://www.example.com"
  }

  expect_failures = [var.domain_name]
}

run "rejects_unknown_price_class" {
  command = plan

  variables {
    price_class = "PriceClass_Cheap"
  }

  expect_failures = [var.price_class]
}

run "rejects_error_path_without_leading_slash" {
  command = plan

  variables {
    error_document_path = "error.html"
  }

  expect_failures = [var.error_document_path]
}

run "extra_hostnames_are_added_to_the_distribution_and_dns" {
  command = plan

  variables {
    domain_name             = "example.com"
    additional_domain_names = ["www.example.com"]
  }

  assert {
    condition     = aws_cloudfront_distribution.site_distribution.aliases == toset(["example.com", "www.example.com"])
    error_message = "The distribution must answer for the primary and the extra hostname."
  }

  assert {
    condition     = aws_acm_certificate.site_certificate[0].subject_alternative_names == toset(["www.example.com"])
    error_message = "The extra hostname must be on the certificate."
  }

  assert {
    condition     = toset(keys(aws_route53_record.site_alias)) == toset(["A", "AAAA"])
    error_message = "The primary hostname's records must keep the keys A and AAAA."
  }

  assert {
    condition     = toset(keys(aws_route53_record.additional_site_alias)) == toset(["www.example.com/A", "www.example.com/AAAA"])
    error_message = "Each extra hostname must get an A and an AAAA alias record."
  }
}

run "no_extra_hostnames_means_no_extra_records" {
  command = plan

  assert {
    condition     = length(aws_route53_record.additional_site_alias) == 0
    error_message = "Without extra hostnames no extra DNS record may be created."
  }
}

run "rejects_extra_hostnames_without_a_domain" {
  command = plan

  variables {
    domain_name             = null
    hosted_zone_id          = null
    additional_domain_names = ["www.example.com"]
  }

  expect_failures = [var.additional_domain_names]
}

run "rejects_extra_hostname_that_repeats_the_domain" {
  command = plan

  variables {
    additional_domain_names = ["www.example.com"]
  }

  expect_failures = [var.additional_domain_names]
}

run "single_page_app_serves_index_with_200" {
  command = plan

  variables {
    error_document_path = "/index.html"
    error_response_code = 200
  }

  assert {
    condition     = length(aws_cloudfront_distribution.site_distribution.custom_error_response) == 2
    error_message = "403 and 404 from the origin must both be mapped."
  }

  assert {
    condition = alltrue([
      for r in aws_cloudfront_distribution.site_distribution.custom_error_response :
      r.response_code == 200 && r.response_page_path == "/index.html"
    ])
    error_message = "Origin errors must be served as /index.html with a 200 status."
  }
}

run "rejects_unsupported_error_response_code" {
  command = plan

  variables {
    error_response_code = 500
  }

  expect_failures = [var.error_response_code]
}
