variable "customer_name" {
  description = "This will be used for the customer/business name"
  type        = string

}

variable "customer_cloudfront_distribution" {
  default     = null
  description = "The CloudFront Distribution for customer"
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

variable "tags" {
  description = "Brinovax Tags"
  type        = map(string)
  default     = {}
}
