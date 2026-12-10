# Bucket des modèles : MODEL_URI de la tâche pointe sur s3://velov-models-<binome>/models/v<N>.
# TP8 étape 4 en code (posée à la main le 10/12, reprise ici pour qu'un apply la reproduise) :
# accès public bloqué, versioning, refus de toute requête hors TLS.
resource "aws_s3_bucket" "models" {
  bucket = "velov-models-${var.binome}"

  # `terraform destroy` est le teardown : il doit supprimer aussi les anciennes versions et les
  # marqueurs de suppression (le piège de TP8 · 10). Le modèle de référence reste dans le registre MLflow.
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "models" {
  bucket = aws_s3_bucket.models.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Les versions gardent les modèles précédents : parade à l'altération d'un artefact (S8).
resource "aws_s3_bucket_versioning" "models" {
  bucket = aws_s3_bucket.models.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Gabarit du cours : un seul Deny sur toute requête où aws:SecureTransport vaut false.
resource "aws_s3_bucket_policy" "models" {
  bucket = aws_s3_bucket.models.id
  policy = templatefile("${path.module}/../deploy/s3/bucket-policy.json", { B = var.binome })

  depends_on = [aws_s3_bucket_public_access_block.models]
}
