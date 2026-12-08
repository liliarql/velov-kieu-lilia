resource "aws_ecr_repository" "api" {
  name                 = "velov-api-${var.binome}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
}