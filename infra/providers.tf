terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
    # TP8 : random_password éphémère (>= 3.7) pour tirer la clé d'API sans l'écrire dans le state.
    random = {
      source  = "hashicorp/random"
      version = ">= 3.7.0"
    }
  }

  # État partagé dans S3, verrou natif (use_lockfile). Le bucket est créé par infra/bootstrap
  # (à lancer une fois avant le premier `terraform init` d'ici) : voir l'ADR 0006.
  backend "s3" {
    bucket       = "velov-tfstate-b11"
    key          = "tp7/terraform.tfstate"
    region       = "eu-north-1"
    profile      = "velov"
    encrypt      = true
    use_lockfile = true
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
