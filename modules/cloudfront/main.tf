locals {
  # One label reused for the OAC name and the origin id inside the distribution
  origin_id = "brinovax-${var.customer_name}-${var.environment}-s3-origin"

  # True when a custom hostname was supplied. Every domain-related resource
  # below is created only when this is true.
  use_custom_domain = var.domain_name != null
}

# AWS-managed cache policy, looked up by name so no policy id is hardcoded
data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

# AWS-managed response headers policy: HSTS, X-Content-Type-Options,
# X-Frame-Options, Referrer-Policy and X-XSS-Protection. Managed policies cost
# nothing and are looked up by name, like the cache policy above.
data "aws_cloudfront_response_headers_policy" "security_headers" {
  count = var.enable_security_headers ? 1 : 0

  name = "Managed-SecurityHeadersPolicy"
}

# Origin Access Control: tells CloudFront to sign every request it sends to S3
# with SigV4. The signature is what lets the bucket policy recognise the caller
# as the CloudFront service acting for this distribution.
resource "aws_cloudfront_origin_access_control" "site_oac" {
  name                              = "brinovax-${var.customer_name}-${var.environment}-oac"
  description                       = "OAC for the ${var.customer_name} ${var.environment} site bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# ---------------------------------------------------------------------------
# Custom domain: certificate
# ---------------------------------------------------------------------------

# TLS certificate for the custom hostname. CloudFront only accepts certificates
# from us-east-1, so this module must be called with a us-east-1 provider.
resource "aws_acm_certificate" "site_certificate" {
  count = local.use_custom_domain ? 1 : 0

  domain_name       = var.domain_name
  validation_method = "DNS"

  # Extra hostnames go on the same certificate. Null (not an empty list) when
  # there are none, so certificates that already exist show no change.
  subject_alternative_names = length(var.additional_domain_names) > 0 ? var.additional_domain_names : null

  tags = merge(var.tags, {
    Customer    = var.customer_name
    Environment = var.environment
  })

  # If the certificate ever has to be replaced, build the new one before
  # removing the old one, because the distribution is still using it.
  lifecycle {
    create_before_destroy = true
  }
}

# The DNS record ACM asks for to prove we control the hostname. ACM also uses
# this record to renew the certificate automatically, so it stays in place.
resource "aws_route53_record" "certificate_validation" {
  for_each = local.use_custom_domain ? {
    for option in aws_acm_certificate.site_certificate[0].domain_validation_options :
    option.domain_name => {
      name   = option.resource_record_name
      type   = option.resource_record_type
      record = option.resource_record_value
    }
  } : {}

  zone_id = var.hosted_zone_id
  name    = each.value.name
  type    = each.value.type
  records = [each.value.record]
  ttl     = 60

  # ACM issues the same validation record for a hostname every time within one
  # account, so an identical record may already exist from an older certificate.
  allow_overwrite = true
}

# Creates nothing in AWS. It makes Terraform wait until ACM has seen the DNS
# record and issued the certificate, so the distribution never receives a
# certificate that is still pending.
resource "aws_acm_certificate_validation" "site_certificate" {
  count = local.use_custom_domain ? 1 : 0

  certificate_arn         = aws_acm_certificate.site_certificate[0].arn
  validation_record_fqdns = [for record in aws_route53_record.certificate_validation : record.fqdn]
}

# ---------------------------------------------------------------------------
# Distribution
# ---------------------------------------------------------------------------

resource "aws_cloudfront_distribution" "site_distribution" {
  enabled             = true
  is_ipv6_enabled     = true
  comment             = "${var.customer_name} ${var.environment} static site"
  default_root_object = var.default_root_object
  price_class         = var.price_class
  http_version        = "http2and3"

  # Hostnames this distribution answers for, besides its *.cloudfront.net name
  aliases = local.use_custom_domain ? concat([var.domain_name], var.additional_domain_names) : null
  # Where CloudFront fetches content from: the private bucket, via the OAC
  origin {
    origin_id                = local.origin_id
    domain_name              = var.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.site_oac.id
  }

  # How every request is handled (there are no other path-specific behaviours yet)
  default_cache_behavior {
    target_origin_id       = local.origin_id
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    cache_policy_id        = data.aws_cloudfront_cache_policy.caching_optimized.id
    compress               = true

    response_headers_policy_id = var.enable_security_headers ? data.aws_cloudfront_response_headers_policy.security_headers[0].id : null
  }

  # A private bucket answers 403 for a missing object, because CloudFront has
  # no permission to list the bucket and S3 will not reveal whether the key
  # exists. Turn both 403 and 404 into the site's error page with a 404 status.
  # Trade-off: a genuine origin permission problem also shows as 404.
  dynamic "custom_error_response" {
    for_each = var.error_document_path != null ? toset([403, 404]) : toset([])

    content {
      error_code            = custom_error_response.value
      response_code         = var.error_response_code
      response_page_path    = var.error_document_path
      error_caching_min_ttl = 60
    }
  }

  # Required block; no country blocking
  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  # Without a custom domain: the default *.cloudfront.net certificate.
  # With one: the ACM certificate, taken from the validation resource so the
  # distribution waits until the certificate has actually been issued.
  viewer_certificate {
    cloudfront_default_certificate = !local.use_custom_domain
    acm_certificate_arn            = local.use_custom_domain ? aws_acm_certificate_validation.site_certificate[0].certificate_arn : null
    ssl_support_method             = local.use_custom_domain ? "sni-only" : null
    minimum_protocol_version       = local.use_custom_domain ? "TLSv1.2_2021" : "TLSv1"
  }

  tags = merge(var.tags, {
    Customer    = var.customer_name
    Environment = var.environment
  })
}

# ---------------------------------------------------------------------------
# Custom domain: DNS
# ---------------------------------------------------------------------------

# Points the hostname at the distribution. A is for IPv4 and AAAA is for IPv6
# (the distribution has IPv6 enabled). These are Route 53 alias records, which
# is why they have an alias block and no ttl or records.
#
# allow_overwrite is deliberately not set: if a record for this hostname
# already exists, the apply fails instead of silently repointing a live site.
resource "aws_route53_record" "site_alias" {
  for_each = local.use_custom_domain ? toset(["A", "AAAA"]) : toset([])

  zone_id = var.hosted_zone_id
  name    = var.domain_name
  type    = each.value

  alias {
    name                   = aws_cloudfront_distribution.site_distribution.domain_name
    zone_id                = aws_cloudfront_distribution.site_distribution.hosted_zone_id
    evaluate_target_health = false
  }
}

# The same pair of alias records for each extra hostname. This is a separate
# resource so the records of the primary hostname keep their addresses in
# state (site_alias["A"] and site_alias["AAAA"]) and are never recreated.
resource "aws_route53_record" "additional_site_alias" {
  for_each = {
    for pair in setproduct(var.additional_domain_names, ["A", "AAAA"]) :
    "${pair[0]}/${pair[1]}" => { name = pair[0], type = pair[1] }
  }

  zone_id = var.hosted_zone_id
  name    = each.value.name
  type    = each.value.type

  alias {
    name                   = aws_cloudfront_distribution.site_distribution.domain_name
    zone_id                = aws_cloudfront_distribution.site_distribution.hosted_zone_id
    evaluate_target_health = false
  }
}