variable "aws_s3_state_bucket" {
  description = "Name of the S3 bucket that stores Terraform state for every configuration in this repository"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.aws_s3_state_bucket))
    error_message = "aws_s3_state_bucket must be a valid S3 bucket name: 3-63 lowercase letters, numbers, dots or hyphens."
  }
}

variable "state_region" {
  description = "AWS region the state bucket lives in"
  type        = string
  default     = "us-east-1"
}

variable "state_version_retention_days" {
  description = "Days to keep superseded state file versions. The ten most recent previous versions are kept regardless"
  type        = number
  default     = 90

  validation {
    condition     = var.state_version_retention_days >= 30
    error_message = "Keep at least 30 days of state history."
  }
}
