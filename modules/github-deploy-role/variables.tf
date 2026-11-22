variable "role_name" {
  description = "Unique IAM role name for this customer and environment."
  type        = string
  validation {
    condition     = length(var.role_name) >= 1 && length(var.role_name) <= 64 && can(regex("^[a-zA-Z0-9_+=,.@-]+$", var.role_name))
    error_message = "role_name must be 1-64 characters and contain only valid IAM role-name characters."
  }
}

variable "oidc_provider_arn" {
  description = "ARN of the existing GitHub OIDC IAM provider in this AWS account."
  type        = string
  validation {
    condition     = can(regex("^arn:aws[a-zA-Z-]*:iam::[0-9]{12}:oidc-provider/token\\.actions\\.githubusercontent\\.com$", var.oidc_provider_arn))
    error_message = "Provide the full ARN of the existing token.actions.githubusercontent.com OIDC provider."
  }
}

variable "github_subject" {
  description = "Exact sub claim emitted by the AUTHORIZED GitHub job (branch- or environment-based, including immutable format if used). Do not use wildcards."
  type        = string
  validation {
    condition     = length(trimspace(var.github_subject)) > 0 && !strcontains(var.github_subject, "*") && !strcontains(var.github_subject, "?")
    error_message = "github_subject must be an explicit, nonempty OIDC subject without IAM wildcard characters."
  }
}

variable "bucket_arn" {
  description = "ARN of this deployment's destination website S3 bucket (not the Terraform state bucket)."
  type        = string
  validation {
    condition     = can(regex("^arn:aws[a-zA-Z-]*:s3:::[a-z0-9][a-z0-9.-]+$", var.bucket_arn))
    error_message = "bucket_arn must be an S3 bucket ARN, e.g. arn:aws:s3:::brinovax-customer-dev-123."
  }
}

variable "cloudfront_distribution_arn" {
  description = "ARN of this environment's CloudFront distribution for cache invalidation."
  type        = string
  validation {
    condition     = can(regex("^arn:aws[a-zA-Z-]*:cloudfront::[0-9]{12}:distribution/[A-Z0-9]+$", var.cloudfront_distribution_arn))
    error_message = "cloudfront_distribution_arn must be an AWS CloudFront distribution ARN."
  }
}

variable "allow_delete_objects" {
  description = "Whether deployment may remove website objects (needed for aws s3 sync --delete). Defaults to false for safety."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags added to the IAM role."
  type        = map(string)
  default     = {}
}
