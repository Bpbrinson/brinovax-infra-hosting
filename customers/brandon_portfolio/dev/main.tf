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

# The three modules used to be called directly from this file. These blocks
# tell Terraform the existing resources moved under module.site, so the
# refactor is recorded as a rename in state, not a destroy and create.
# They can be deleted once both environments have been applied.
moved {
  from = module.website_storage
  to   = module.site.module.website_storage
}

moved {
  from = module.website_cdn
  to   = module.site.module.website_cdn
}

moved {
  from = module.github_deploy
  to   = module.site.module.github_deploy
}
