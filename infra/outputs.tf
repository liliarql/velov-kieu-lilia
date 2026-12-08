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

output "cluster_name" {
  description = "Cluster ECS (scripts/task_ip.sh et update-service l'utilisent)"
  value       = aws_ecs_cluster.api.name
}

output "service_name" {
  description = "Service ECS"
  value       = aws_ecs_service.api.name
}

output "model_uri" {
  description = "MODEL_URI passée à la tâche"
  value       = local.model_uri
}

output "log_group" {
  description = "Journaux de la tâche"
  value       = aws_cloudwatch_log_group.api.name
}
