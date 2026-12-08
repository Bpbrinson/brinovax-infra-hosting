variable "customer_name" {
  description = "Customer or business name, used in resource names and tags"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.customer_name)) && length(var.customer_name) <= 40
    error_message = "customer_name must be lowercase letters, numbers and single hyphens, 40 characters or fewer."
  }
}

variable "environment" {
  description = "Deployment environment"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "Environment must be dev or prod."
  }
}

variable "bucket_regional_domain_name" {
  description = "Regional domain name of the private S3 origin bucket (output of the s3-static-site module)"
  type        = string
}

variable "default_root_object" {
  description = "Object CloudFront returns when a visitor requests the site root (/)"
  type        = string
  default     = "index.html"
}

variable "price_class" {
  description = "Which edge locations serve the site. PriceClass_100 is the cheapest (North America and Europe)"
  type        = string
  default     = "PriceClass_100"

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.price_class)
    error_message = "price_class must be PriceClass_100, PriceClass_200 or PriceClass_All."
  }
}

variable "enable_security_headers" {
  description = "Attach the AWS-managed SecurityHeadersPolicy (HSTS, nosniff, frame options, referrer policy) to every response"
  type        = bool
  default     = true
}

variable "error_document_path" {
  description = "Path of the page returned, with a 404 status, when the origin answers 403 or 404. Must start with a slash. Set to null to pass origin errors through unchanged"
  type        = string
  default     = "/error.html"

  validation {
    condition     = var.error_document_path == null || can(regex("^/.+", var.error_document_path))
    error_message = "error_document_path must start with a slash, for example /error.html, or be null."
  }
}

variable "domain_name" {
  description = "Custom hostname for the site, for example portfolio.example.com. Leave null to use only the *.cloudfront.net name"
  type        = string
  default     = null

  validation {
    condition     = var.domain_name == null || can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", var.domain_name))
    error_message = "domain_name must be a lowercase hostname such as portfolio.example.com, with no scheme or trailing dot."
  }
}

variable "hosted_zone_id" {
  description = "Id of the Route 53 hosted zone that holds domain_name. Required when domain_name is set"
  type        = string
  default     = null

  validation {
    condition     = (var.domain_name == null) == (var.hosted_zone_id == null)
    error_message = "domain_name and hosted_zone_id must be set together, or both left null."
  }
}

variable "tags" {
  description = "Extra tags to apply to the distribution"
  type        = map(string)
  default     = {}
}
