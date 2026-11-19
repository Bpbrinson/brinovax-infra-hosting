terraform {
  required_version = "~> 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  backend "s3" {
    bucket       = "brinovax-state-bucket-7598"
    key          = "bootstrap/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.state_region


  default_tags {
    tags = {
      "ManagedBy" = "terraform"
      "Project"   = "Brinovax"
    }
  }
}
