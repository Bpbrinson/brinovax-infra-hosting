# Account-level roles used by this repository's own GitHub Actions workflows.
# NOT YET APPLIED. See BRANDON_ACTION_CHECKLIST.md before running apply.

module "terraform_plan_role" {
  source = "../../modules/github-terraform-plan-role"

  role_name         = "brinovax-terraform-plan"
  oidc_provider_arn = var.github_oidc_provider_arn
  github_subject    = var.github_oidc_subject
  state_bucket_arn  = "arn:aws:s3:::${var.state_bucket_name}"
}
