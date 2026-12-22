# Development environment for the brandon-portfolio site.
# All resource logic lives in modules/static-site-hosting; this file only
# supplies this environment's values.

module "site" {
  source = "../../../modules/static-site-hosting"

  customer_name = var.customer_name
  environment   = var.environment

  domain_name    = var.domain_name
  hosted_zone_id = var.zone_id

  github_oidc_provider_arn = var.github_oidc_provider_arn
  github_oidc_subject      = var.github_oidc_subject
}
