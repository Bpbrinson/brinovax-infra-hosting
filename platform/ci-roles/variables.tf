variable "github_oidc_provider_arn" {
  description = "ARN of the GitHub OIDC provider that already exists in this AWS account"
  type        = string
}

variable "github_oidc_subject" {
  description = "Exact sub claim of the infrastructure repository's terraform-plan GitHub environment"
  type        = string

  validation {
    condition     = endswith(var.github_oidc_subject, ":environment:terraform-plan")
    error_message = "github_oidc_subject must end with :environment:terraform-plan."
  }
}

variable "state_bucket_name" {
  description = "Name of the Terraform state bucket the plan role reads"
  type        = string
}
