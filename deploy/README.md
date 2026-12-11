# Déploiement AWS (S7, TP7 et TP8)

Gabarits fournis : chaque `${VARIABLE}` est remplacée au moment de l'utiliser, jamais dans le
fichier commité (il ne doit contenir ni identifiant de compte ni clé).

| Fichier | Rôle |
|---|---|
| `env.sh.example` | variables du binôme, à copier en `deploy/env.sh` (ignoré par git) |
| `ecs/trust.json` | qui peut endosser les rôles : le service `ecs-tasks.amazonaws.com` |
| `ecs/task-policy.json` | rôle de tâche : lire `models/` dans votre bucket, rien d'autre |
| `ecs/taskdef.json` | définition de tâche Fargate : 0,5 vCPU / 1 Go, deux rôles, `MODEL_URI`, journaux |
| `ecs/secret-policy.json` | TP8 : rôle d'exécution, lecture des secrets `velov/<B>/*` |
| `s3/bucket-policy.json` | TP8 : refuse tout accès au bucket hors TLS |

## Rendre un gabarit

`envsubst` n'existe pas dans Git Bash ni sur macOS sans gettext, et laisse passer une variable
vide. Le script du dépôt échoue au contraire si une variable manque :

```bash
. deploy/env.sh
python scripts/render.py deploy/ecs/taskdef.json > /tmp/td.json
aws ecs register-task-definition --cli-input-json file:///tmp/td.json
```

## Région

Un compte créé avec « Sign up for AWS (new) » a une région imposée (Europe : `eu-north-1`) et
aucune autre n'est utilisable. Mettre cette région dans `deploy/env.sh` ; toutes les commandes du
TP la reprennent. Un compte « advanced » garde `eu-west-3`.

## Étape 2 : exporter le champion

L'API charge un dossier `model.joblib` + `metadata.json` (empreinte vérifiée), le même que
`velov.export` produit depuis S4. On dépose ce dossier sur S3, et `MODEL_URI` le désigne :

```bash
# sur la VM, MLFLOW_TRACKING_URI positionnée
python -m velov.export --alias champion --out export/champion
# sur le poste
scp -r vm:~/velov-mlops/export/champion export/
export MODEL_VERSION=$(python -c "import json; print(json.load(open('export/champion/metadata.json'))['registry']['version'])")
aws s3 sync export/champion s3://velov-models-$B/models/v$MODEL_VERSION/
MODEL_URI=s3://velov-models-$B/models/v$MODEL_VERSION uvicorn velov.api.main:app
```

Reporter `MODEL_VERSION` dans `deploy/env.sh`.

## Redéployer depuis zéro avec Terraform (ADR 0006)

Toute l'infrastructure est dans `infra/` ; seul le bucket de l'état Terraform est créé à part, par
`infra/bootstrap/`, parce qu'il doit exister avant le premier `terraform init`. Vérifié le 10/12/2026
par un `plan` contre le compte (lecture seule) : 5 créations pour le bootstrap, 21 pour `infra/`.

```bash
. deploy/env.sh                                    # B, AWS_REGION, PATH vers aws ; profil AWS "velov"
cd infra/bootstrap && terraform init && terraform apply && cd ../..   # 1. bucket d'état (une fois)
cd infra
# terraform.tfvars (ignoré par git) : binome = "b11", allowed_cidrs = ["<IP de la salle>/32"]
terraform init && terraform apply                  # 2. ECR, S3, IAM, secret, réseau, cluster ; 0 tâche
cd ..
# 3. l'image : ECR est vide après un apply sur un compte neuf (tags immuables = commit court).
#    Attention : IMG dans env.sh contient déjà un tag ; on repart du nom du dépôt.
REPO=$ACCOUNT.dkr.ecr.$AWS_REGION.amazonaws.com/velov-api-$B
TAG=$(git rev-parse --short HEAD)
aws ecr get-login-password | docker login --username AWS --password-stdin "${REPO%%/*}"
docker build -t "$REPO:$TAG" . && docker push "$REPO:$TAG"
# 4. le modèle : le champion exporté du registre (section « Étape 2 » ci-dessus), ici la v3
MODEL_VERSION=$(python -c "import json; print(json.load(open('export/champion/metadata.json', encoding='utf-8'))['registry']['version'])")
aws s3 sync export/champion "s3://velov-models-$B/models/v$MODEL_VERSION/"
# 5. la tâche, avec l'image et le modèle qu'on vient de publier
cd infra && terraform apply -var image_tag="$TAG" -var model_version="$MODEL_VERSION" -var desired_count=1
aws ecs wait services-stable --cluster "velov-$B" --services api && cd .. && ./scripts/task_ip.sh
```

L'ordre compte : avec `desired_count=1` avant les étapes 3 et 4, la tâche échoue (image ou modèle
introuvable) et ECS la relance en boucle.

## Fin de séance et teardown

- Fin de séance : `terraform apply` dans `infra/` sans `-var desired_count` (0 tâche par défaut).
- Fin de projet, avec Terraform : `terraform destroy` dans `infra/` (buckets vidés, versions comprises,
  grâce à `force_destroy` ; secret supprimé sans délai), puis `terraform destroy` dans `infra/bootstrap/`.
  `destroy` ne fait que désenregistrer les définitions de tâche (INACTIVE) : les supprimer pour qu'elles
  sortent de l'index des tags, puis vérifier :

  ```bash
  aws ecs list-task-definitions --family-prefix velov-api-$B --status INACTIVE --query 'taskDefinitionArns' --output text \
    | xargs -r aws ecs delete-task-definitions --task-definitions
  B=b11 bash scripts/verif_teardown.sh     # l'index des tags se vide en quelques heures (cluster, service INACTIVE)
  ```
- Sans Terraform (état perdu) : `./scripts/teardown.sh --dry-run`, relire, puis `./scripts/teardown.sh`.
  C'est ce qui a été fait le 10/12/2026 : le bucket d'état a été supprimé avec le reste, d'où le bootstrap.
- `./scripts/task_ip.sh` donne l'IP publique de la tâche en cours.
