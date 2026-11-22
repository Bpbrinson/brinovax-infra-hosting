terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0, < 7.0"
    }
  }
}

# AWS provider configuration belongs in the calling root module.
# Reuse the existing account-level GitHub OIDC provider; do not create one here.
