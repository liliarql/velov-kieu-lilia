# Étape 3 : VPC par défaut et groupe de sécurité ouvert sur le port 8000 aux seules IP autorisées.

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

resource "aws_security_group" "api" {
  name        = "velov-api-${var.binome}"
  description = "API velov"
  vpc_id      = data.aws_vpc.default.id
}

# Une règle par IP autorisée (salle de cours, poste en télétravail), toujours en /32.
resource "aws_vpc_security_group_ingress_rule" "api" {
  for_each = toset(var.allowed_cidrs)

  security_group_id = aws_security_group.api.id
  ip_protocol       = "tcp"
  from_port         = 8000
  to_port           = 8000
  cidr_ipv4         = each.value
}

# Sortie nécessaire pour tirer l'image (ECR), lire le modèle (S3) et écrire les journaux.
# Terraform supprime la règle de sortie par défaut d'AWS : il faut la redéclarer.
resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.api.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}
