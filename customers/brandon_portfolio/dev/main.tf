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

module "github_deploy" {
  source = "../../../modules/github-deploy-role"

  role_name         = "brinovax-${var.customer_name}-${var.environment}-deploy"
  oidc_provider_arn = var.github_oidc_provider_arn
  github_subject    = var.github_oidc_subject

  bucket_arn                  = module.website_storage.bucket_arn
  cloudfront_distribution_arn = module.website_cdn.distribution_arn

  # Needed for `aws s3 sync --delete`, which removes files no longer in the site
  allow_delete_objects = true

  tags = {
    Project     = "BrinovaX"
    Customer    = var.customer_name
    Environment = var.environment
  }
}