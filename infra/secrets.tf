# TP8 étape 3 : la clé d'API dans Secrets Manager, injectée dans la tâche Fargate.
#
# La valeur ne passe par aucun fichier : elle est tirée par un random_password ÉPHÉMÈRE (jamais
# écrit dans le state) et envoyée à AWS par un attribut write-only (secret_string_wo, lui non plus
# jamais stocké dans le state). Ni le dépôt, ni l'image, ni le state S3, ni la définition de tâche
# (qui ne contient que l'ARN) ne connaissent la clé.
#
# Rotation : terraform apply -var api_key_version=<N+1> -var desired_count=1, puis
# aws ecs update-service --force-new-deployment (la tâche ne lit le secret qu'au démarrage).

ephemeral "random_password" "api_key" {
  length  = 64
  special = false # en-tête HTTP sans caractère à échapper ; 64 caractères [A-Za-z0-9] ≈ 380 bits
}

resource "aws_secretsmanager_secret" "api_key" {
  name        = "velov/${var.binome}/api-key"
  description = "Cle d'API de l'API velov (en-tete X-API-Key)"

  # Suppression immédiate au teardown (sinon 7 jours minimum avant que le nom soit libéré).
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "api_key" {
  secret_id                = aws_secretsmanager_secret.api_key.id
  secret_string_wo         = ephemeral.random_password.api_key.result
  secret_string_wo_version = var.api_key_version
}

# Le rôle d'exécution (agent ECS) lit le secret au démarrage de la tâche ; l'application, elle,
# reçoit seulement la variable API_KEY. Gabarit du cours : GetSecretValue sur velov/<binome>/* seulement.
resource "aws_iam_role_policy" "exec_read_api_key" {
  name = "lire-cle-api"
  role = aws_iam_role.exec.id
  policy = templatefile("${path.module}/../deploy/ecs/secret-policy.json", {
    AWS_REGION = var.aws_region
    ACCOUNT    = data.aws_caller_identity.current.account_id
    B          = var.binome
  })
}
