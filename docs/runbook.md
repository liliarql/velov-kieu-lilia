# Runbook : API velov-availability

## 1. Périmètre

L'API prédit la disponibilité des vélos à H+1. L'image embarque le modèle et ses
métadonnées ; PostgreSQL journalise les prédictions. MLflow n'est pas nécessaire
au serving et reste arrêté pendant les mesures TP5.

Ce runbook concerne les mesures **locales Windows/WSL2 et Docker Desktop**, avec
8 CPU visibles et 7,61 Gio de RAM Docker. La capacité n'a pas été validée sur VM.
Consulter les [protocoles et résultats TP5](../README.md#performance-tp5).
Exécuter les commandes depuis la racine du dépôt avec le contexte Docker local.
Prérequis : `.env` contenant `POSTGRES_PASSWORD` et image avec un modèle valide.

## 2. Démarrer, arrêter et changer de configuration

Configuration w1, un worker et quota de 1 CPU :

```bash
docker compose up -d api
docker update --cpus 1 "$(docker compose ps -q api)"
curl -i http://localhost:8000/ready
```

Configuration w2, deux workers et quota de 2 CPU, avec la même image et le même modèle :

```bash
docker compose -f compose.yaml -f compose.workers.yaml up -d api
docker update --cpus 2 "$(docker compose ps -q api)"
curl -i http://localhost:8000/ready
```

Pour revenir de w2 à w1, réexécuter les commandes w1. Après toute recréation de
conteneur, réappliquer le quota CPU et vérifier la configuration effective :

```bash
docker inspect --format '{{json .Config.Cmd}}' "$(docker compose ps -q api)"
docker inspect --format '{{.HostConfig.NanoCpus}}' "$(docker compose ps -q api)"
```

Attendu : un worker par défaut en w1, `--workers 2` en w2 ; `NanoCpus` vaut
respectivement `1000000000` et `2000000000`.
Si l'image n'existe pas, produire le modèle avant le build (README), puis lancer
`docker compose up -d --build api`. Ne pas reconstruire ou réentraîner entre les
deux configurations d'une comparaison.

Avant les mesures, arrêter MLflow sans arrêter PostgreSQL :

```bash
docker compose -f compose.yaml -f compose.mlflow.yaml stop mlflow
docker compose -f compose.yaml -f compose.mlflow.yaml ps -a mlflow
```

MLflow doit être arrêté. Pour arrêter seulement l'API : `docker compose stop api`.
Ne pas utiliser `docker compose down -v` pour un incident : cela efface les volumes.

## 3. SLO et capacité mesurée (EX-16)

SLO : **p95 ≤ 200 ms sur `POST /v1/predict`**, avec moins de 1 % d'erreurs pour
qualifier un palier, conformément au script de résumé. L'essai initial de préparation
doit présenter 0 % d'erreurs. Exclure `/health` des statistiques de prédiction.

| Configuration | Meilleur débit observé sous SLO | Usagers | p95 | Erreurs | Premier palier hors SLO |
|---|---:|---:|---:|---:|---|
| w1 : 1 worker / 1 CPU | 21,7 req/s | 25 | 100 ms | 0 % | 50 usagers : 800 ms |
| w2 : 2 workers / 2 CPU | 21,7 req/s | 25 | 91 ms | 0 % | 50 usagers : 670 ms |

Campagnes du 17 novembre 2026 : échauffement séparé de 1 minute, puis cinq paliers
10/25/50/100/150 usagers de 2 minutes chacun. Ces valeurs sont les meilleurs paliers
mesurés sous SLO, pas un plafond exact ni une garantie de production. Les 42,5 req/s
observées à 150 usagers en w1 ont un p95 de 2 700 ms et ne sont pas une capacité sous SLO.

Deux workers ne doublent pas la capacité observée. En w2, les relevés CPU API aux
paliers 100 et 150 sont de 197,90 % et 199,13 %, avec 477,6 et 480,1 MiB de mémoire.
Ajouter un worker ne constitue donc pas une solution validée à la latence sur ce poste.

## 4. Surveillance et actions près du plafond

| Vérification | Commande | Résultat attendu |
|---|---|---|
| Processus vivant | `curl -i http://localhost:8000/health` | HTTP 200 |
| Modèle chargé | `curl -i http://localhost:8000/ready` | HTTP 200 et version attendue |
| Identité du modèle | `curl -s http://localhost:8000/v1/model` | Version et SHA-256 de la campagne |
| CPU et mémoire | `docker stats --no-stream` | Interpréter selon le quota et la charge |
| Erreurs API/DB | `docker compose logs --tail=100 api db` | Pas d'erreur de chargement ou de journalisation |

Seuils opérationnels proposés pour ce poste, distincts des résultats mesurés :

- **Préalerte** vers 17 req/s (80 % du débit sous SLO observé) ou p95 ≥ 150 ms :
  examiner CPU, mémoire, logs et évolution du trafic ; différer les charges non urgentes.
  Cette marge est un choix d'exploitation, pas un palier supplémentaire mesuré.
- **SLO dépassé** si p95 > 200 ms ou erreurs ≥ 1 % sur la fenêtre observée :
  réduire temporairement le trafic à la source et enregistrer les métriques.
  Le service actuel ne possède pas de limiteur automatique de débit.
- Vérifier les ressources du générateur Locust pendant les tests et arrêter les
  services inutiles. Reprendre le même protocole pour confirmer une capacité.
- Si la dégradation suit le passage à w2, revenir à w1 avec les commandes de la
  section 2, puis vérifier `/ready` et une prédiction. Garder modèle et DB inchangés.

Le principal coût mesuré parmi les quatre étapes de `_predict()` est la prédiction
(p50 4,373 ms), suivie des features (2,869 ms). Ce microbenchmark exclut HTTP et DB :
il ne prouve pas à lui seul la cause de toute la saturation du service.

## 5. Incidents

| Symptôme | Diagnostic | Action |
|---|---|---|
| `/ready` renvoie 503 | Lire les logs API, vérifier modèle, metadata et versions | Restaurer un couple modèle/metadata valide et reconstruire l'image si nécessaire |
| Conteneur arrêté ou redémarrages | `docker compose ps -a` et logs | Corriger la cause, relancer et vérifier `/ready` |
| Latence élevée sans erreur HTTP | Examiner p95, CPU, RAM, charge DB | Appliquer la section 4 ; HTTP 200 seul ne prouve pas le respect du SLO |
| Erreur de journalisation | Logs API/DB et santé de `db` | Rétablir PostgreSQL ; l'API peut prédire malgré des traces manquantes |

## 6. Refaire les mesures

Locust tourne hors image API, dans le venv du poste. Employer un préfixe neuf pour
chaque campagne et noter le commit, la configuration et l'heure :

```bash
source .venv/bin/activate
bash loadtest/paliers.sh http://localhost:8000 nouvelle-campagne
python loadtest/summary.py results/nouvelle-campagne --markdown
```

Conserver des ressources CPU pour Locust et relever son utilisation pendant les
paliers. Une campagne sur VM sera documentée séparément, avec Locust sur le poste
et l'API sur la VM ; la capacité locale ne lui est pas directement transférable.


## 7. Incident « clé divulguée » (TP8)

Périmètre : VM derrière le proxy HTTPS et service ECS Fargate. Procédure à exécuter en cas
d’incident ; aucune rotation chronométrée n’est revendiquée dans ce document.

### Symptôme et diagnostic

Une clé apparaît dans Git, un log, une capture ou un message, ou des appels métier inattendus
sont observés. Noter l’heure, l’environnement et le responsable sans recopier la valeur.
Examiner les logs proxy/API et l’historique Git ; vérifier la révision ECS et l’ARN du secret,
pas sa valeur. Une hausse de 401 seule peut aussi être une ancienne configuration client.
Une suppression du fichier ou du commit ne révoque pas une clé déjà divulguée.

### Action sur la VM

1. Prévenir l’autre membre du binôme. Si l’abus est actif, restreindre immédiatement l’accès
   réseau ou arrêter l’API le temps de la rotation.
2. Générer une nouvelle clé via un gestionnaire de secrets ou un terminal privé ; remplacer
   `API_KEY` dans le `.env` de la VM, jamais dans Git. Ne pas afficher la clé, activer `set -x`
   ou joindre un `docker compose config/inspect` contenant sa valeur.
3. Depuis la racine du dépôt sur la VM, recréer l’API (un simple restart ne relit pas `.env`) :

```bash
docker compose up -d --no-deps --force-recreate api
```

4. Mettre à jour le client par un canal privé et effectuer la vérification ci-dessous via le
   proxy HTTPS. Ne pas utiliser le port HTTP direct pour transporter la nouvelle clé.

### Action sur Fargate

1. Charger l’environnement du binôme et confirmer compte, région et service avant toute mutation.
   En cas d’abus, contenir immédiatement en arrêtant le service (`desired_count=0`) ou en
   restreignant les IP autorisées ; la disponibilité peut être interrompue.
2. Incrémenter durablement `api_key_version` dans la configuration Terraform locale (valeur
   supérieure à la version déployée), puis relire le plan. Conserver ce numéro pour les prochains
   apply : ne pas revenir à la valeur par défaut. Terraform génère et écrit la nouvelle clé
   dans Secrets Manager sans l’inscrire dans le state.

```bash
terraform -chdir=infra plan
terraform -chdir=infra apply
```

3. Faire renouveler les tâches pour injecter la nouvelle valeur, même si l’ARN ne change pas.
   Si le service était arrêté pour contenir l’incident, le remettre à 1 seulement quand les
   accès et la distribution de la clé sont prêts ; reporter ce choix dans Terraform.

```bash
aws ecs update-service --cluster "velov-$B" --service api --force-new-deployment
aws ecs wait services-stable --cluster "velov-$B" --services api
```

4. Vérifier qu’aucune ancienne tâche ne tourne encore ; actualiser l’IP via
   [task_ip.sh](../scripts/task_ip.sh). Fournir la clé au client par un canal privé, sans afficher
   de `SecretString` dans un terminal partagé. L’accès Fargate direct actuel est HTTP : ne pas
   envoyer une clé de production sur cet accès ; prévoir TLS pour un service hors TP.

### Vérification et escalade

Pour chaque environnement : `/health` et `/ready` répondent 200 sans clé ; un payload valide
sur `/v1/predict` et `/v1/predict/batch` donne 401 sans clé et avec l’ancienne clé, 200 avec
la nouvelle. Utiliser un client privé qui ne journalise pas l’en-tête ; conserver uniquement
l’heure, les codes HTTP et la révision, jamais les clés. Les tests automatisés du contrat
sont dans [test_security.py](../tests/test_security.py) ; ils ne prouvent pas une rotation déployée.

Si l’ancienne clé fonctionne encore, vérifier les anciennes tâches, l’IP et les clients ciblés ;
maintenir le confinement. En cas d’échec IAM/Secrets Manager, de suspicion d’accès AWS compromis
ou d’abus persistant, prévenir le binôme puis l’enseignant/administrateur du compte. Révoquer
également tout credential AWS compromis, conserver les traces expurgées et ne pas réutiliser
la clé divulguée pour un rollback. Ne pas lancer le teardown comme procédure d’incident.
