module "website_storage" {
  source = "../../../modules/s3-static-site"

  customer_name = var.customer_name
  environment   = var.environment

  # Lets the bucket policy allow reads from this one distribution only
  customer_cloudfront_distribution = module.website_cdn.distribution_arn

  tags = {
    ManagedBy = "Terraform"
    Project   = "BrinovaX"
  }
}

module "website_cdn" {
  source = "../../../modules/cloudfront"

  customer_name = var.customer_name
  environment   = var.environment

  # The private bucket is the distribution's origin
  bucket_regional_domain_name = module.website_storage.bucket_regional_domain_name

  # Custom hostname and the Route 53 zone it lives in (both null = no custom domain)
  domain_name    = var.domain_name
  hosted_zone_id = var.zone_id

  tags = {
    ManagedBy = "Terraform"
    Project   = "BrinovaX"
  }
}

data "aws_route53_zone" "route53_zone_id" {
  zone_id = var.zone_id
}
