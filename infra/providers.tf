terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

provider "aws" {
  region  = var.aws_region
  profile = "velov"

  default_tags {
    tags = {
      Project = "velov"
      Owner   = var.binome
    }
  }
}
