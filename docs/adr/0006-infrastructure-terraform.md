# ADR-0006 : Décrire l'infrastructure AWS en Terraform, avec un état distant amorcé à part

- Statut : accepté
- Date : 10/12/2026
- Auteurs : binôme b11 (rédaction Lilia Quispe, à relire par Kieu Minh Dung)

## Contexte

Le TP7 et le TP8 déploient l'API sur AWS (ADR 0003) : dépôt ECR, bucket des modèles, deux rôles IAM,
journaux, groupe de sécurité, cluster et service Fargate, puis au TP8 le secret de la clé d'API
(ADR 0004) et le verrouillage du bucket. Le cours fournit des commandes `aws` et des gabarits JSON
(`deploy/`), à rendre avec `envsubst` ou `scripts/render.py`, et un script de teardown.

Contraintes :

- **Deux postes** : Kieu et Lilia modifient la même infrastructure, parfois le même jour.
- **Budget** : le service ne doit tourner que pendant les séances, et tout doit être supprimé en fin
  de TP8 (EX-22), vérifié par les tags.
- **Secrets** : S7 rappelle que l'état Terraform peut contenir des secrets en clair ; il ne doit
  jamais être dans le dépôt.
- **Exigence de l'enseignant** : l'infrastructure doit rester reproductible depuis le dépôt, y compris
  après le teardown.

Ce qui s'est passé : l'infrastructure a été décrite en Terraform au TP7 (ECR et S3 par Kieu, puis état
migré dans S3 avec verrou ; rôles, réseau, journaux et service par Lilia ; secret au TP8). Le teardown
du 10/12 a été fait avec `scripts/teardown.sh`, qui a aussi supprimé le bucket de l'état : sans lui,
`terraform init` échoue (`S3 bucket "velov-tfstate-b11" does not exist`).

## Options envisagées

| Option | Avantages | Inconvénients |
|---|---|---|
| A. Commandes `aws` et gabarits du cours, `teardown.sh` | Exactement les commandes du TP ; aucun outil de plus | Aucun état : ce qui existe se déduit de mémoire. L'ordre de création et de suppression est à la main (le teardown du 10/12 a buté sur `s3api list-object-versions` et a fini en boto3). Rien ne montre l'écart entre le dépôt et le compte |
| B. Terraform, état local | Plan relu avant chaque changement ; `destroy` en une commande | L'état n'existe que sur un poste : l'autre membre du binôme travaille à l'aveugle, ou écrase les changements. L'état local risque d'être commité |
| C. **Terraform, état dans S3 chiffré, verrou natif (`use_lockfile`), bucket d'état créé par `infra/bootstrap`** | Un seul état pour les deux postes, verrouillé pendant un apply ; versions de l'état conservées ; plan relu, `destroy` comme teardown ; les gabarits du cours restent la source (`templatefile`) | Le bucket d'état ne peut pas se créer lui-même : il faut une petite configuration d'amorçage, à état local. Un outil à installer (Terraform ≥ 1.10) |
| D. CloudFormation ou CDK | Service AWS, l'état est géré par AWS (pas de bucket d'état pour CloudFormation) | Nouveau langage pour le binôme en fin de module ; les gabarits JSON du cours ne se réutilisent pas tels quels ; CDK demande aussi un amorçage (`cdk bootstrap`) |

## Décision

Nous retenons **C** : Terraform avec l'état dans S3, chiffré et verrouillé, et un dossier
`infra/bootstrap` qui crée le bucket d'état (versionné, chiffré, accès public bloqué, refus hors TLS).

- C'est la seule option où les deux postes partagent la même vue de l'infrastructure, avec un verrou :
  la contrainte qui nous a fait quitter l'état local au TP7.
- Le teardown devient `terraform destroy` dans `infra/` puis dans `infra/bootstrap`. Les buckets ont
  `force_destroy` (versions comprises), le secret est supprimé sans délai de récupération.
- Le verrouillage du bucket des modèles de l'étape 4 du TP8 (versioning, politique TLS), d'abord posé
  à la main, est décrit dans `infra/s3.tf` : un apply le reproduit.
- Vérifié le 10/12/2026 par des `plan` contre le compte, qui ne créent rien : 5 créations pour le
  bootstrap, 21 pour `infra/` (toute l'infrastructure du TP7 et du TP8).

## Conséquences

- **Plus facile** : redéployer depuis le dépôt (procédure dans `deploy/README.md`), relire un plan
  avant chaque changement, voir l'écart entre le dépôt et le compte, tout supprimer en deux commandes.
- **À respecter** : l'état de `infra/bootstrap` est local (une ressource, sans secret). Depuis un autre
  poste, l'importer avant de le détruire : `terraform import aws_s3_bucket.tfstate velov-tfstate-b11`.
- **Ordre de redéploiement** : un compte vide n'a ni image dans ECR ni modèle dans S3. Créer
  l'infrastructure à 0 tâche, pousser l'image, déposer le modèle, puis seulement passer à 1 tâche.
- **Secrets** : la clé d'API n'entre pas dans l'état (valeur éphémère, attribut write-only, ADR 0004).
  L'état contient encore des identifiants de ressources et l'identifiant du compte : il reste hors du
  dépôt (`*.tfstate` dans `.gitignore`), dans un bucket chiffré, accessible au seul utilisateur IAM du binôme.
- **Risque accepté** : `force_destroy` supprime les anciennes versions du modèle sur S3 au `destroy`. Le
  modèle de référence reste dans le registre MLflow, d'où il se réexporte.
- **Ce qu'on ne refait pas** : supprimer le bucket d'état avec un script quand Terraform gère encore
  l'infrastructure. Le teardown par script reste le plan B, quand l'état est perdu.

## Ce qui ferait changer d'avis

- **Plusieurs environnements ou une équipe plus grande** : découper en modules, un état par
  environnement, et faire tourner `terraform plan` dans la CI sur chaque pull request.
- **Une organisation qui impose CloudFormation** (Control Tower, StackSets, politiques de conformité
  déjà écrites en CloudFormation) : option D, pour s'aligner sur ses outils et ses contrôles.
- **Fin du besoin cloud** : si le service ne vit plus que sur la VM, cet ADR est remplacé et `infra/`
  archivé, après un dernier `destroy`.
