terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Uncomment for remote state (recommended for team usage)
  # backend "s3" {
  #   bucket         = "my-terraform-state-bucket"
  #   key            = "pilot-light-dr/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "terraform-locks"
  #   encrypt        = true
  # }
}

# Primary Region Provider
provider "aws" {
  region = var.primary_region

  default_tags {
    tags = {
      Project     = "pilot-light-dr"
      Environment = "production"
      ManagedBy   = "terraform"
    }
  }
}

# DR Region Provider
provider "aws" {
  alias  = "dr"
  region = var.dr_region

  default_tags {
    tags = {
      Project     = "pilot-light-dr"
      Environment = "dr"
      ManagedBy   = "terraform"
    }
  }
}
