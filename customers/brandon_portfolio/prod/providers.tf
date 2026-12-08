terraform {
  required_version = "~> 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }

  # Backend blocks cannot use variables, so the bucket and key are literal.
  # The key is what keeps this environment's state apart from every other one.
  backend "s3" {
    bucket       = "brinovax-state-bucket-7598"
    key          = "customers/brandon_portfolio/prod/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

# us-east-1 is required: CloudFront only accepts ACM certificates from there.
provider "aws" {
  region = "us-east-1"

  default_tags {
    tags = {
      ManagedBy = "Terraform"
      Project   = "BrinovaX"
    }
  }
}
