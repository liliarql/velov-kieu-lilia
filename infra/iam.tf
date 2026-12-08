# Étape 3 : deux rôles endossés par ecs-tasks.amazonaws.com (deploy/ecs/trust.json).

# Rôle d'exécution : utilisé par l'agent ECS pour tirer l'image sur ECR et écrire les journaux.
resource "aws_iam_role" "exec" {
  name               = "velov-exec-${var.binome}"
  assume_role_policy = file("${path.module}/../deploy/ecs/trust.json")
}

resource "aws_iam_role_policy_attachment" "exec" {
  role       = aws_iam_role.exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Rôle de tâche : utilisé par l'application (boto3) ; lire models/ dans le bucket, rien d'autre.
resource "aws_iam_role" "task" {
  name               = "velov-task-${var.binome}"
  assume_role_policy = file("${path.module}/../deploy/ecs/trust.json")
}

resource "aws_iam_role_policy" "task_read_models" {
  name   = "lire-modele"
  role   = aws_iam_role.task.id
  policy = templatefile("${path.module}/../deploy/ecs/task-policy.json", { B = var.binome })
}
