variable "role_name" {
  description = "Name of the IAM role"
  type        = string

  validation {
    condition     = length(var.role_name) >= 1 && length(var.role_name) <= 64 && can(regex("^[a-zA-Z0-9_+=,.@-]+$", var.role_name))
    error_message = "role_name must be 1-64 characters and contain only valid IAM role-name characters."
  }
}

variable "oidc_provider_arn" {
  description = "ARN of the existing GitHub OIDC IAM provider in this AWS account"
  type        = string

  validation {
    condition     = can(regex("^arn:aws[a-zA-Z-]*:iam::[0-9]{12}:oidc-provider/token\\.actions\\.githubusercontent\\.com$", var.oidc_provider_arn))
    error_message = "Provide the full ARN of the existing token.actions.githubusercontent.com OIDC provider."
  }
}

variable "github_subject" {
  description = "Exact sub claim of the one GitHub Actions context allowed to run plans. No wildcards"
  type        = string

  validation {
    condition     = length(trimspace(var.github_subject)) > 0 && !strcontains(var.github_subject, "*") && !strcontains(var.github_subject, "?")
    error_message = "github_subject must be an explicit, nonempty OIDC subject without IAM wildcard characters."
  }
}

variable "state_bucket_arn" {
  description = "ARN of the Terraform state bucket"
  type        = string

  validation {
    condition     = can(regex("^arn:aws[a-zA-Z-]*:s3:::[a-z0-9][a-z0-9.-]+$", var.state_bucket_arn))
    error_message = "state_bucket_arn must be an S3 bucket ARN."
  }
}

variable "managed_bucket_prefix" {
  description = "Name prefix of the buckets Terraform manages. The role can read the settings of buckets that start with it"
  type        = string
  default     = "brinovax-"
}

variable "managed_role_prefix" {
  description = "Name prefix of the IAM roles Terraform manages. The role can read roles that start with it"
  type        = string
  default     = "brinovax-"
}

variable "tags" {
  description = "Tags added to the IAM role"
  type        = map(string)
  default     = {}
}
