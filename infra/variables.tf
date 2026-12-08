variable "aws_region" {
  description = "Region AWS"
  type        = string
  default     = "eu-north-1"
}

variable "binome" {
  description = "Identifiant du binome"
  type        = string
}


# Étape 3 : service Fargate

variable "image_tag" {
  description = "Tag de l'image dans ECR : le commit court qui l'a construite (étape 1)"
  type        = string
  default     = "2604804"
}

variable "model_version" {
  description = "N du dossier s3://velov-models-<binome>/models/v<N> (version du champion, étape 2)"
  type        = string
  default     = "3" # champion v3 du registre local du TP4 (08/12) ; à vérifier contre le registre de la VM
}

variable "desired_count" {
  description = "Nombre de tâches : 1 pendant la séance, 0 en fin de TP7 (le service reste défini)"
  type        = number
  default     = 0 # éteint hors séance (08/12) ; en cours : terraform apply -var desired_count=1
}

variable "allowed_cidrs" {
  description = "IP autorisées sur le port 8000, en /32 (salle de cours, télétravail). Pas de valeur par défaut : à mettre dans terraform.tfvars, ignoré par git, pour ne publier aucune IP."
  type        = list(string)

  validation {
    condition     = alltrue([for c in var.allowed_cidrs : endswith(c, "/32")])
    error_message = "Chaque IP autorisée doit être en /32 : jamais 0.0.0.0/0."
  }
}
