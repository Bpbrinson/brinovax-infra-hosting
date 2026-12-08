variable "customer_name" {
  description = "Customer or business name. Becomes part of the bucket name, so it must be lowercase letters, numbers and single hyphens"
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

variable "customer_cloudfront_distribution" {
  description = "ARN of the one CloudFront distribution allowed to read this bucket. Leave null to create the bucket with no read access at all"
  type        = string
  default     = null

  validation {
    condition     = var.customer_cloudfront_distribution == null || can(regex("^arn:aws[a-zA-Z-]*:cloudfront::[0-9]{12}:distribution/[A-Z0-9]+$", var.customer_cloudfront_distribution))
    error_message = "customer_cloudfront_distribution must be a CloudFront distribution ARN, or null."
  }
}

variable "noncurrent_version_retention_days" {
  description = "Days to keep replaced or deleted object versions before they expire. This is the rollback window for S3 version restores"
  type        = number
  default     = 30

  validation {
    condition     = var.noncurrent_version_retention_days >= 1 && var.noncurrent_version_retention_days <= 365
    error_message = "noncurrent_version_retention_days must be between 1 and 365."
  }
}

variable "tags" {
  description = "Extra tags for the bucket, merged with the Customer and Environment tags"
  type        = map(string)
  default     = {}
}
