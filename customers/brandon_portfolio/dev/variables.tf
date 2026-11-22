variable "customer_name" {
  description = "Is the customer's name"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.customer_name)) && length(var.customer_name) <= 40
    error_message = "customer_name must be lowercase letters, numbers and single hyphens, 40 characters or fewer."
  }
}

variable "environment" {
  description = "environment"
  type        = string
  default     = "dev"
}

variable "zone_id" {
  description = "route53 zoneid"
  type        = string
  default     = null
}

variable "domain_name" {
  description = "domain name"
  type        = string
  default     = null
}

variable "github_oidc_provider_arn" {
  description = "ARN of the GitHub OIDC provider that already exists in this AWS account"
  type        = string
}

variable "github_oidc_subject" {
  description = "Exact sub claim of the GitHub Actions job allowed to deploy this environment"
  type        = string
}