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

Mise à jour du 10/12 (ADR 0006) : le nouveau backend se prépare avec `infra/bootstrap`, qui recrée
le bucket d'état ; `infra/` reproduit ensuite toute l'infrastructure (plans vérifiés : 5 puis 21
créations). Ne le faire qu'**après** la capture `docs/teardown.png` : les ressources recréées portent
les tags `Project=velov` et `Owner=b11` et réapparaîtraient dans le contrôle.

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

## Contrôle du 10/12/2026, 14:53 UTC (Lilia)

Relancé avec [scripts/verif_teardown.sh](../scripts/verif_teardown.sh) (lectures seulement) :

```text
## API de tags (Project=velov, Owner=b11)        7 ARN (10 à 14:02 et à 14:30 UTC)
## Rôles IAM velov-*                             []
## Recherche directe par service
clusters ECS actifs, définitions de tâche ACTIVE, dépôts ECR, buckets S3, secrets (même en
attente de suppression), journaux /velov, groupes de sécurité velov, interfaces réseau velov,
IP élastiques : aucun
budgets : velov-b11-tp7 (conservé jusqu'à fin janvier, comme le demande le sujet)

## État réel de chaque ARN encore indexé
security-group-rule/sgr-0689391d125022d36      n'existe plus (InvalidSecurityGroupRuleId.NotFound)
security-group-rule/sgr-039b1b72a2665de8b      n'existe plus (InvalidSecurityGroupRuleId.NotFound)
security-group-rule/sgr-00f0ce1ac26d275f0      n'existe plus (InvalidSecurityGroupRuleId.NotFound)
security-group-rule/sgr-03967929f00dfe6da      n'existe plus (InvalidSecurityGroupRuleId.NotFound)
cluster/velov-b11                              INACTIVE
service/velov-b11/api                          INACTIVE
task/velov-b11/5371af49e9c843b5a3f6f3306f09b9b6  STOPPED
```

**Lecture.** Plus aucune ressource n'existe ni ne coûte : les 7 ARN restants sont des entrées
d'index de l'API de tags pour des ressources supprimées (règles introuvables) ou terminées
(cluster et service INACTIVE, tâche STOPPED). L'index se vide de lui-même : les trois définitions de
tâche, encore listées à 14:30, en sont sorties à 14:53. La condition du sujet « deux listes vides »
n'est donc **pas encore** remplie pour la liste des tags ; la liste des rôles IAM l'est.

**Pour terminer la preuve** (aucune ressource à recréer, rien à laisser allumé) :

1. Relancer `B=b11 bash scripts/verif_teardown.sh` jusqu'à ce que la section « API de tags »
   affiche `<vide>`.
2. Faire alors la capture de la console **Tag Editor** (région `eu-north-1`, tags `Project=velov`
   et `Owner=b11`, liste vide, date visible) et la commiter en `docs/teardown.png`.
3. Si l'index n'est toujours pas vide le jour du rendu : plan B du sujet (TP8 · 11), ce relevé
   ligne par ligne, avec la capture de la liste telle qu'elle est.

## Redéploiement du 10/12 et second teardown du 11/12 (Lilia)

Le 10/12 à 15:27 UTC, la procédure de redéploiement de l'ADR 0006 a été jouée depuis le poste de
Lilia (bootstrap, `infra/`, image `60cd281`, modèle v3) ; une tâche a tourné jusqu'à 15:57 UTC, puis
le service est resté à 0 tâche. Le 11/12 à 08:56 UTC, le contrôle listait donc 12 ressources actives.

Second teardown, par Terraform cette fois (plans de destruction relus avant) :

| Étape | Résultat |
|---|---|
| `terraform destroy` dans `infra/` | 19 ressources détruites (service, cluster, définition de tâche, ECR et image, bucket des modèles et ses versions, secret, rôles et politiques IAM, journaux, groupe de sécurité et règles) |
| `terraform destroy` dans `infra/bootstrap/` | 5 ressources détruites (bucket de l'état et sa configuration) |
| `aws ecs delete-task-definitions` (révisions 4 et 5, INACTIVE) | DELETE_IN_PROGRESS : `destroy` ne fait que les désenregistrer |

Contrôle du 11/12 à 09:02 UTC : recherche directe vide pour tous les services, rôles IAM `velov-*` : `[]`,
budget conservé. L'index des tags garde 6 entrées de ressources mortes (règles NotFound ; cluster,
service et définitions de tâche INACTIVE), qui s'effacent d'elles-mêmes : celles de la veille avaient
disparu le lendemain matin. La capture `docs/teardown.png` se fait dès que l'index est vide.

## IA déclarée

Codex a relu et complété le script (backend S3, anciennes task definitions, attente des
tâches et filtres tags), exécuté les commandes autorisées et consigné les résultats réels.
La syntaxe shell a été vérifiée ; la limite de la CLI et les vérifications encore en attente
sont explicitement documentées.
