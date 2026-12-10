# Amorçage : le bucket qui contient l'état Terraform de infra/ (ADR 0006).
#
# infra/ garde son état dans S3 (backend "s3"), mais ce bucket doit exister avant le premier
# `terraform init` de infra/ : il ne peut pas se créer lui-même. Cette petite configuration le crée,
# avec un état LOCAL (infra/bootstrap/terraform.tfstate, ignoré par git, une seule ressource
# sans secret). Ordre :
#
#   cd infra/bootstrap && terraform init && terraform apply     # 1. le bucket d'état
#   cd .. && terraform init && terraform apply                  # 2. l'infrastructure du TP7-TP8
#
# Teardown, dans l'ordre inverse : terraform destroy dans infra/, puis ici.
# Depuis un autre poste (état local absent) :
#   terraform import aws_s3_bucket.tfstate velov-tfstate-<binome>, puis terraform destroy.

terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

variable "aws_region" {
  description = "Région AWS (la seule autorisée sur le compte du binôme)"
  type        = string
  default     = "eu-north-1"
}

variable "binome" {
  description = "Identifiant du binôme, suffixe de tous les noms"
  type        = string
  default     = "b11"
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

resource "aws_s3_bucket" "tfstate" {
  bucket = "velov-tfstate-${var.binome}"

  # Le teardown doit pouvoir le supprimer en une commande, versions comprises. L'état d'infra/ n'a
  # plus de valeur une fois l'infrastructure détruite : on accepte de le perdre avec le bucket.
  force_destroy = true
}

# Les versions gardent les états précédents : retour arrière possible après un apply raté.
resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Même règle que le bucket des modèles (deploy/s3/bucket-policy.json) : aucun accès hors TLS.
resource "aws_s3_bucket_policy" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "RefuserHorsTLS"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.tfstate.arn, "${aws_s3_bucket.tfstate.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })

  # La politique se pose après le blocage d'accès public (sinon conflit possible au premier apply).
  depends_on = [aws_s3_bucket_public_access_block.tfstate]
}

output "state_bucket" {
  description = "Bucket à indiquer dans le backend s3 de infra/providers.tf"
  value       = aws_s3_bucket.tfstate.bucket
}
