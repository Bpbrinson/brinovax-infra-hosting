# prod environment for the brinovax-website site.
# All resource logic lives in modules/static-site-hosting; this file only
# supplies this environment's values.

module "site" {
  source = "../../../modules/static-site-hosting"

  customer_name = var.customer_name
  environment   = var.environment

  domain_name    = var.domain_name
  hosted_zone_id = var.zone_id

  # The site also answers on www, with the same content
  additional_domain_names = ["www.brinovax.com"]

  # The site is a single-page app. Only index.html exists in the bucket, so
  # every other path is answered with index.html and a 200 status, and the app
  # shows the right page.
  error_document_path = "/index.html"
  error_response_code = 200

  github_oidc_provider_arn = var.github_oidc_provider_arn
  github_oidc_subject      = var.github_oidc_subject
}
