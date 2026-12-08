terraform {
  required_version = "~> 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# AWS provider configuration belongs in the calling root module.
# Reuse the existing account-level GitHub OIDC provider; do not create one here.
