variable "aws_s3_state_bucket" {
  description = "Backend state bucket"
  type        = string
}

variable "state_region" {
  description = "Region for resources"
  type        = string
  default     = "us-east-1"
}