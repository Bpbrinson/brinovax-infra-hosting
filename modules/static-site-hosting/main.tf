# One hosted website environment: a private bucket, a CloudFront distribution
# in front of it, and the IAM role its deployment workflow assumes.
#
# Root modules call this once per customer per environment. Keeping the wiring
# here means dev and prod cannot differ in structure, only in input values.

locals {
  # Platform tags are set here as well as in the root module's provider
  # default_tags, so a caller that forgets default_tags still gets them.
  platform_tags = merge({
    ManagedBy = "Terraform"
    Project   = "BrinovaX"
  }, var.tags)

  # The deploy role module does not know the customer or environment, so the
  # tags that identify them are added here.
  environment_tags = merge(local.platform_tags, {
    Customer    = var.customer_name
    Environment = var.environment
  })
}

module "website_storage" {
  source = "../s3-static-site"

  customer_name = var.customer_name
  environment   = var.environment

  # Lets the bucket policy allow reads from this one distribution only
  customer_cloudfront_distribution = module.website_cdn.distribution_arn

  noncurrent_version_retention_days = var.noncurrent_version_retention_days

  tags = local.platform_tags
}

module "website_cdn" {
  source = "../cloudfront"

  customer_name = var.customer_name
  environment   = var.environment

  # The private bucket is the distribution's origin
  bucket_regional_domain_name = module.website_storage.bucket_regional_domain_name

  # Custom hostname and the Route 53 zone it lives in (both null = no custom domain)
  domain_name             = var.domain_name
  additional_domain_names = var.additional_domain_names
  hosted_zone_id          = var.hosted_zone_id

  price_class             = var.price_class
  enable_security_headers = var.enable_security_headers
  error_document_path     = var.error_document_path
  error_response_code     = var.error_response_code

  tags = local.platform_tags
}

module "github_deploy" {
  source = "../github-deploy-role"

  role_name         = "brinovax-${var.customer_name}-${var.environment}-deploy"
  oidc_provider_arn = var.github_oidc_provider_arn
  github_subject    = var.github_oidc_subject

  bucket_arn                  = module.website_storage.bucket_arn
  cloudfront_distribution_arn = module.website_cdn.distribution_arn

  # Needed for `aws s3 sync --delete`, which removes files no longer in the site
  allow_delete_objects = var.allow_delete_objects

  tags = local.environment_tags
}
