# TP8 — Teardown B11

Date : 10/12/2026. Région utilisée : `eu-north-1`. Profil : `velov`.

## Exécution réelle

Après lecture du script et dry-run, le teardown a été lancé. Les opérations suivantes
ont abouti : arrêt et suppression du service ECS, suppression du cluster, demande de
suppression des task definitions 1 à 3, suppression du dépôt ECR et de ses images, suppression
de toutes les versions et marqueurs S3 puis des buckets `velov-models-b11` et
`velov-tfstate-b11`, suppression immédiate du secret API, des deux rôles IAM et de leurs
politiques, du log group et du security group. L’alerte budget n’a pas été modifiée.

La CLI AWS locale a échoué sur `s3api list-object-versions` avec `badly formed help string`.
Le script s’est arrêté à cette étape ; la suppression S3 puis les opérations restantes ont
été effectuées avec boto3, dans le même profil et la même région. Il ne faut donc pas
présenter cette exécution comme un passage du script sans erreur.

Le backend Terraform a été supprimé : ne pas relancer `terraform apply` avec cette ancienne
configuration sans préparer explicitement un nouveau backend. Aucune ressource de la VM
n’a été supprimée.

## Vérification

- [Résultat tags et IAM horodaté](teardown-verification.json).
- [État direct des ressources encore indexées](teardown-resource-status.json).

Le contrôle direct montre le cluster INACTIVE avec zéro tâche et zéro service actif,
aucune interface réseau ciblée et aucun security group ciblé. Les trois task definitions
sont DELETE_IN_PROGRESS : leur suppression est asynchrone.

La vérification initiale des tags n’est **pas vide** ; elle conserve des ARN ECS/EC2.
Les rôles IAM `velov-*` sont absents. Ne pas déclarer la condition « deux listes vides »
validée avant un nouveau contrôle après propagation et fin des suppressions.

Commandes de contrôle du sujet (lecture seule) :

```bash
aws resourcegroupstaggingapi get-resources --region eu-north-1 \
  --tag-filters Key=Project,Values=velov Key=Owner,Values=b11 \
  --query 'ResourceTagMappingList[].ResourceARN' --output json
aws iam list-roles --query "Roles[?starts_with(RoleName, 'velov-')].RoleName" --output json
```

Il reste à joindre la capture datée demandée par le sujet (`docs/teardown.png`) et à
vérifier la console Tag Editor. Aucun résultat de console ni capture n’est inventé ici.
Les preuves et les modifications restent à versionner pour le rendu final.

## IA déclarée

Codex a relu et complété le script (backend S3, anciennes task definitions, attente des
tâches et filtres tags), exécuté les commandes autorisées et consigné les résultats réels.
La syntaxe shell a été vérifiée ; la limite de la CLI et les vérifications encore en attente
sont explicitement documentées.
