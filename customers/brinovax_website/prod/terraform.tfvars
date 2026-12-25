# Copy to terraform.tfvars and replace every placeholder.
# Nothing here is a secret, but the account id, hosted zone id and repository
# ids identify your AWS account and GitHub repository.

environment   = "prod"
customer_name = "brinovax-website"

# Route 53 hosted zone that contains domain_name, and the hostname to serve.
# Remove both lines to use only the *.cloudfront.net hostname.
zone_id     = "Z04530132QLOPN7TEMFYD"
domain_name = "brinovax.com"

# The GitHub OIDC provider already registered in the AWS account
github_oidc_provider_arn = "arn:aws:iam::724843234768:oidc-provider/token.actions.githubusercontent.com"

# The sub claim GitHub sends for a job that uses the "prod" environment in the
# website repository. Print the real value from a workflow run before relying
# on it; see docs/CUSTOMER_ONBOARDING.md.
github_oidc_subject = "repo:Bpbrinson@120956416/brinovax-public-website@1305961788:environment:prod"