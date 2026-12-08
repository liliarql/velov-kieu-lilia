output "ecr_repository_url" {
  description = "URL du repository ECR"
  value       = aws_ecr_repository.api.repository_url
}

output "ecr_repository_name" {
  description = "Nom du repository ECR"
  value       = aws_ecr_repository.api.name
}

output "s3_bucket_name" {
  description = "Nom du bucket S3 des modeles"
  value       = aws_s3_bucket.models.bucket
}