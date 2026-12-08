# Copy to terraform.tfvars and replace every placeholder.
# Nothing here is a secret, but the account id, hosted zone id and repository
# ids identify your AWS account and GitHub repository.

environment   = "__ENV__"
customer_name = "__CUSTOMER_NAME__"

# Route 53 hosted zone that contains domain_name, and the hostname to serve.
# Remove both lines to use only the *.cloudfront.net hostname.
zone_id     = "Z0000000000000EXAMPLE"
domain_name = "__DOMAIN__"

# The GitHub OIDC provider already registered in the AWS account
github_oidc_provider_arn = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"

# The sub claim GitHub sends for a job that uses the "__ENV__" environment in the
# website repository. Print the real value from a workflow run before relying
# on it; see docs/CUSTOMER_ONBOARDING.md.
github_oidc_subject = "repo:example-org/example-site:environment:__ENV__"
