variable "customer_name" {
  description = "Customer or business name, used in every resource name. Lowercase letters, numbers and single hyphens"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.customer_name)) && length(var.customer_name) <= 40
    error_message = "customer_name must be lowercase letters, numbers and single hyphens, 40 characters or fewer."
  }
}

variable "environment" {
  description = "Deployment environment: dev or prod"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "Environment must be dev or prod."
  }
}

variable "domain_name" {
  description = "Custom hostname for the site, for example www.example.com. Leave null to use only the *.cloudfront.net name"
  type        = string
  default     = null
}

variable "additional_domain_names" {
  description = "Extra hostnames served by the same distribution, for example www.example.com next to example.com. They must be in the same hosted zone as domain_name"
  type        = list(string)
  default     = []
}

variable "hosted_zone_id" {
  description = "Id of the Route 53 hosted zone that holds domain_name. Required when domain_name is set"
  type        = string
  default     = null
}

variable "github_oidc_provider_arn" {
  description = "ARN of the GitHub OIDC identity provider that already exists in this AWS account"
  type        = string
}

variable "github_oidc_subject" {
  description = "Exact sub claim of the one GitHub Actions context allowed to deploy this environment. No wildcards"
  type        = string

  # A dev role that trusts the prod subject (or the reverse) would defeat the
  # environment boundary, so the subject must name this environment.
  validation {
    condition     = endswith(var.github_oidc_subject, ":environment:${var.environment}")
    error_message = "github_oidc_subject must end with :environment:<environment> and match this module's environment."
  }
}

variable "allow_delete_objects" {
  description = "Whether the deploy role may delete objects, which `aws s3 sync --delete` needs"
  type        = bool
  default     = true
}

variable "noncurrent_version_retention_days" {
  description = "Days to keep replaced or deleted object versions in the site bucket"
  type        = number
  default     = 30
}

variable "price_class" {
  description = "CloudFront price class. PriceClass_100 is the cheapest (North America and Europe)"
  type        = string
  default     = "PriceClass_100"
}

variable "enable_security_headers" {
  description = "Attach the AWS-managed security headers policy to the distribution"
  type        = bool
  default     = true
}

variable "error_document_path" {
  description = "Page returned with a 404 status for missing content. Null passes origin errors through"
  type        = string
  default     = "/error.html"
}

variable "error_response_code" {
  description = "Status sent with error_document_path: 404, or 200 for a single-page app whose error_document_path is /index.html"
  type        = number
  default     = 404
}

variable "tags" {
  description = "Extra tags for every taggable resource, on top of Customer and Environment"
  type        = map(string)
  default     = {}
}
