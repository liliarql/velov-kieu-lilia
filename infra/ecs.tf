# Étape 3 : cluster, définition de tâche et service Fargate à une tâche.

data "aws_caller_identity" "current" {}

locals {
  image     = "${aws_ecr_repository.api.repository_url}:${var.image_tag}"
  model_uri = "s3://${aws_s3_bucket.models.bucket}/models/v${var.model_version}"

  # Gabarit du cours (deploy/ecs/taskdef.json) rendu par Terraform : une seule source pour la
  # définition du conteneur (image, MODEL_URI, healthcheck, awslogs).
  taskdef = jsondecode(templatefile("${path.module}/../deploy/ecs/taskdef.json", {
    B             = var.binome
    ACCOUNT       = data.aws_caller_identity.current.account_id
    AWS_REGION    = var.aws_region
    IMG           = local.image
    MODEL_VERSION = var.model_version
    SECRET_ARN    = aws_secretsmanager_secret.api_key.arn # TP8 : l'ARN seulement, jamais la valeur
  }))
}

resource "aws_ecs_cluster" "api" {
  name = "velov-${var.binome}"
}

resource "aws_ecs_task_definition" "api" {
  family                   = local.taskdef.family
  network_mode             = local.taskdef.networkMode
  requires_compatibilities = local.taskdef.requiresCompatibilities
  cpu                      = local.taskdef.cpu
  memory                   = local.taskdef.memory
  execution_role_arn       = aws_iam_role.exec.arn
  task_role_arn            = aws_iam_role.task.arn
  container_definitions    = jsonencode(local.taskdef.containerDefinitions)

  runtime_platform {
    cpu_architecture        = local.taskdef.runtimePlatform.cpuArchitecture
    operating_system_family = local.taskdef.runtimePlatform.operatingSystemFamily
  }
}

resource "aws_ecs_service" "api" {
  name            = "api"
  cluster         = aws_ecs_cluster.api.id
  task_definition = aws_ecs_task_definition.api.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"
  propagate_tags  = "SERVICE"

  network_configuration {
    subnets          = data.aws_subnets.default.ids
    security_groups  = [aws_security_group.api.id]
    assign_public_ip = true
  }

  # La tâche écrit dans le log group et a besoin du rôle d'exécution dès son démarrage.
  # TP8 : le secret doit avoir une valeur, et le rôle d'exécution le droit de la lire, AVANT le
  # démarrage ; sinon la tâche s'arrête sur ResourceInitializationError (secretsmanager).
  depends_on = [
    aws_cloudwatch_log_group.api,
    aws_iam_role_policy_attachment.exec,
    aws_iam_role_policy.task_read_models,
    aws_iam_role_policy.exec_read_api_key,
    aws_secretsmanager_secret_version.api_key,
  ]
}
