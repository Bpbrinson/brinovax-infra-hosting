variable "customer_name" {
  description = "Customer/business name, used in resource names and tags"
  type        = string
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
}

variable "domain_name" {
  description = "Custom hostname for the site, for example portfolio.example.com. Leave null to use only the *.cloudfront.net name"
  type        = string
  default     = null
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
