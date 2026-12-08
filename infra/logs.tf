# Étape 3 : journaux de la tâche (pilote awslogs), conservés 7 jours.
resource "aws_cloudwatch_log_group" "api" {
  name              = "/velov/${var.binome}"
  retention_in_days = 7
}
