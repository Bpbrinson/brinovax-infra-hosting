variable "customer_name" {
  description = "Customer name used in resource names. Lowercase letters, numbers and single hyphens"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.customer_name)) && length(var.customer_name) <= 40
    error_message = "customer_name must be lowercase letters, numbers and single hyphens, 40 characters or fewer."
  }
}

variable "environment" {
  description = "Environment this root module manages. Fixed to prod: this directory's state key and resources belong to prod only"
  type        = string
  default     = "prod"

  # Guards against copying the wrong terraform.tfvars into this directory.
  validation {
    condition     = var.environment == "prod"
    error_message = "This root module manages the prod environment only. Run the other environment from its own directory."
  }
}

variable "zone_id" {
  description = "Id of the Route 53 hosted zone that holds domain_name. Leave null together with domain_name for no custom domain"
  type        = string
  default     = null
}

variable "domain_name" {
  description = "Hostname this environment is served on. Leave null to use the *.cloudfront.net name"
  type        = string
  default     = null
}

variable "github_oidc_provider_arn" {
  description = "ARN of the GitHub OIDC provider that already exists in this AWS account"
  type        = string
}

variable "github_oidc_subject" {
  description = "Exact sub claim of the GitHub Actions job allowed to deploy this environment. Must end with :environment:prod"
  type        = string

  # The prod role must only ever trust the prod GitHub environment.
  validation {
    condition     = endswith(var.github_oidc_subject, ":environment:prod")
    error_message = "github_oidc_subject must end with :environment:prod. This root module creates the prod deploy role."
  }
}
