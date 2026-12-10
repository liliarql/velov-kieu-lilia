# Runbook : API velov-availability

Public : une personne d'astreinte qui ne connaît pas le projet et doit rétablir le service.
Sections 1 à 9 : exploitation sur la VM (S6) ; section 10 : clé d'API divulguée (TP8) ;
annexe A : mesures locales du TP5 (configurations w1 / w2).

## 1. Vue d'ensemble
- Le service prédit le nombre de vélos disponibles dans 1 h, par station Vélo'v (`POST /v1/predict`).
  Chaque prédiction est journalisée dans PostgreSQL (table `predictions`) pour mesurer l'erreur réelle à H+1.
- Schéma : poste → **proxy Nginx (443, TLS)** → `api:8000` → `db` (PostgreSQL). Prometheus lit `api:8000/metrics`
  toutes les 15 s ; Grafana lit Prometheus ; `velov.monitor` lit la base avec un rôle en lecture seule.
- Dépendances : PostgreSQL (journalisation ; l'API sert sans lui), le modèle dans l'image (`models/`),
  MLflow (registre, pour livrer un nouveau modèle seulement).

## 2. Démarrer / arrêter
`.env` déclare `COMPOSE_FILE=compose.yaml:compose.mlflow.yaml:compose.monitoring.yaml` : toute commande
`docker compose` (release.sh compris) lance les trois fichiers, sans `-f`. Sur un poste Windows, ajouter
`COMPOSE_PATH_SEPARATOR=:` (le séparateur par défaut y est `;`).
```bash
docker compose up -d                 # démarrer toute la stack
docker compose down                  # arrêter (sans -v : les volumes pgdata, promdata, grafanadata restent)
docker compose restart api           # redémarrer un seul service
docker compose ps                    # état ; seul le proxy doit publier sur 0.0.0.0 (80, 443)
```
Première installation sur la VM : `./scripts/make_cert.sh <ip-vm>`, `./scripts/make_htpasswd.sh`, puis
`docker compose up -d`, puis `./scripts/make_ro_role.sh` (la base doit tourner).

## 3. Vérifier que tout va bien
Depuis le poste, avec le certificat de la VM. Jamais `curl -k` ni `verify=False` : ils acceptent n'importe quel
serveur, y compris un attaquant au milieu.
```bash
# récupérer le certificat (jamais la clé, qui ne quitte pas la VM)
mkdir -p certs
scp <user>@<ip-vm>:~/velov-mlops/certs/velov.crt certs/
openssl x509 -in certs/velov.crt -noout -ext subjectAltName -enddate   # l'IP de la VM, et la date d'expiration
VM=<ip-vm>
```

| Vérification (S6 · 09) | Commande | Résultat attendu |
|---|---|---|
| HTTP redirigé vers HTTPS | `curl -s -o /dev/null -w "%{http_code} %{redirect_url}\n" http://$VM/ready` | `301 https://<ip-vm>/ready` |
| Certificat refusé sans `--cacert` | `curl -sS https://$VM/ready` | `curl: (60)` (erreur de certificat) |
| Le modèle est chargé | `curl -s --cacert certs/velov.crt https://$VM/ready` | `{"status":"ready","model_version":"0.1.0"}` |
| Les métriques ne sortent pas | `curl -s --cacert certs/velov.crt -o /dev/null -w "%{http_code}\n" https://$VM/metrics` | `404` |
| API arrêtée, proxy vivant | `docker compose stop api`, puis l'appel `/ready` ; ensuite `docker compose start api` | `502` |
| Port de l'API fermé | `curl -m 5 http://$VM:8000/health` | échec de connexion |
| Prometheus protégé | `curl -s --cacert certs/velov.crt -o /dev/null -w "%{http_code}\n" https://$VM/prometheus/` | `401` (200 avec l'identifiant) |
| Clé d'API exigée (TP8) | `curl -s --cacert certs/velov.crt -o /dev/null -w "%{http_code}\n" -X POST https://$VM/v1/predict -H "Content-Type: application/json" --data @payload.json` | `401` ; `200` avec `-H "X-API-Key: $API_KEY"` |
| Grafana | navigateur : `https://<ip-vm>/grafana/` | page de connexion, puis le tableau « Vélo'v · API de prédiction » |

Mesuré en local le 2026-11-20 (VM injoignable, `VM=127.0.0.1`) : 301, 60, 200, 404, 502 ; Prometheus 401 sans
identifiant ou avec un mauvais, 200 avec le bon ; ports 8000, 3000, 9090, 5000 et 5432 refusés depuis l'adresse
réseau du poste, 443 accepté.

Le certificat expire au bout de 90 jours. Pour le renouveler : `./scripts/make_cert.sh <ip-vm>` puis
`docker compose restart proxy`, et redistribuer `velov.crt` aux clients.

## 4. Incidents connus
| Symptôme | Cause probable | Diagnostic | Action |
|---|---|---|---|
| `502` sur toutes les routes | L'API ne tourne pas ; le proxy, si | `docker compose ps api` ; `docker compose logs proxy` : `connect() failed (111: Connection refused)` | `docker compose start api` ; sinon section 7, ApiInjoignable |
| `504` | L'API répond plus lentement que `proxy_read_timeout` (10 s) | latence dans Grafana ; en-tête `X-Process-Time-Ms` | section 7, LatenceHorsSLO |
| Échec TLS côté client | Mauvais certificat, IP absente du SAN, ou certificat expiré | `openssl x509 -in certs/velov.crt -noout -ext subjectAltName -enddate` | recopier `velov.crt`, ou le régénérer (section 3) |
| `429` | Limite de débit du proxy dépassée (100 req/s par IP pour l'API, au-dessus de la capacité mesurée) | `docker compose logs proxy` | un client qui s'emballe ; ne relever la limite qu'après une mesure de capacité |
| `413` | Corps de requête au-delà de 1 Mo | `docker compose logs proxy` | un batch est limité à 1000 lignes (environ 150 Ko) : requête anormale |
| `/ready` renvoie 503 | Modèle absent ou empreinte invalide | `docker compose logs api` : « Empreinte invalide » ou « introuvable » | `./scripts/release.sh` (réexporte le champion) |
| Prometheus : cible DOWN, erreur 404 | Image de l'API sans instrumentateur | `curl -s 127.0.0.1:8000/metrics` sur la VM | `docker compose up -d --build api` |
| Le port 8000 répond depuis le réseau | Docker Compose < 2.24 ignore `!reset` | `docker compose version` ; `docker compose ps` | `compose.yaml` publie l'API sur `127.0.0.1` : vérifier que cette ligne est intacte |

## 5. Déployer une nouvelle version du modèle (EX-18)
Stratégie : **shadow, puis bascule**. Une seule VM, un seul conteneur API : pas de répartiteur
pour un canary. Le challenger est d'abord évalué sur le trafic réel, sans servir de réponse.

1. Shadow (24 h minimum, un jour de semaine compris) : les prédictions du challenger sont journalisées
   avec sa `model_version`, à côté de celles du champion ; MAE des deux à H+1, globale et en heures de pointe.
2. Bascule si les trois critères tiennent : MAE du challenger meilleure d'au moins 2 % (règle de promotion,
   S4), p95 de l'API sous 200 ms au palier de 50 usagers, aucune erreur 5xx pendant le test de charge.
   `python -m velov.promote --apply` puis `./scripts/release.sh` sur la VM.
3. Retour arrière, sans discuter, dans l'heure qui suit la bascule si : p95 au-dessus de 200 ms pendant
   5 minutes, taux de 5xx au-dessus de 1 %, ou `/ready` en 503.
   Commande : `./scripts/release.sh previous-champion` (ou relancer l'image précédente, déjà sur la VM).

## 6. Performance et capacité (EX-16)
- **SLO** : 95 % des requêtes `/v1/predict` en moins de 200 ms, moins de 1 % d'erreurs, mesuré par
  Locust depuis un autre poste que l'API (`loadtest/paliers.sh`, puis `loadtest/summary.py`).
  Depuis le TP8, Locust doit recevoir la clé : `API_KEY` dans l'environnement, sinon il ne mesure que des 401.
- **Capacité mesurée par le binôme** (TP5, poste local, détail en annexe A) : 21,7 req/s sous le SLO
  à 25 usagers, en w1 (1 worker / 1 CPU, p95 100 ms) comme en w2 (2 workers / 2 CPU, p95 91 ms) ;
  premier palier hors SLO à 50 usagers. Cette capacité n'a pas été remesurée sur la VM.
- **Quand on approche du plafond** : préalerte vers 17 req/s ou p95 ≥ 150 ms (annexe A.4). Deux workers
  n'ont pas doublé la capacité mesurée : ne pas compter sur `--workers 2` sans remesurer.
- **Symptôme « latence élevée »** : comparer l'en-tête `X-Process-Time-Ms` (temps dans l'API) à la latence
  vue par Locust. Proches : le calcul sature le CPU. Très différents : attente avant traitement ou réseau.

## 7. Alertes (EX-20)
Règles dans `docker/prometheus/alerts.yml`, état sur `https://<ip-vm>/prometheus/alerts` : `inactive`, `pending`
(condition vraie depuis moins longtemps que le `for`), `firing`. Toutes en gravité `page` : des utilisateurs
sont touchés maintenant.

| Alerte | Condition | Diagnostic | Action |
|---|---|---|---|
| **ApiInjoignable** | `up{job="velov-api"} == 0` pendant 1 min | `docker compose ps api`, `docker compose logs --tail 50 api` | `docker compose start api` ; en boucle de redémarrage : image précédente (section 5) |
| **LatenceHorsSLO** | SLI (part des `/v1/predict` sous 200 ms, 5 min) < 0,95 pendant 5 min | Débit dans Grafana : pic de trafic, ou API plus lente à trafic égal ? `X-Process-Time-Ms` proche de la latence : calcul ; très inférieur : file d'attente | Surcharge : section 6 (workers) ; juste après une livraison : retour arrière (section 5) |
| **LatenceBurnRate** | `(1 - SLI) / 0,05 > 14,4` sur 1 h **et** sur 5 min, pendant 2 min | Comme LatenceHorsSLO ; ici le budget d'erreur mensuel fond (2 % consommés en 1 h) | Même action, en priorité |
| **Erreurs5xx** | Plus de 1 % de 5xx sur `/v1/predict*` pendant 5 min | `docker compose logs api` : traces d'exception | Juste après une livraison : retour arrière ; sinon corriger la cause (modèle, entrée) |

Réglages et leur raison :
- **`for: 5m` sur la latence** : un pic qui se résorbe seul ne réveille personne, une surcharge qui dure, si.
  Mesuré en local le 2026-11-20 : SLI tombé à 0,66 sous Locust (toute la stack sur un seul poste),
  LatenceHorsSLO `pending` puis `firing` 5 min plus tard ; API arrêtée, ApiInjoignable `pending` 31 s après,
  `firing` 1 min plus tard.
- **Burn rate** : SLO de 95 % sur 30 jours, donc un budget de 5 %. Le facteur 14,4 consomme 2 % du budget en
  1 h (14,4 × 1 h / 720 h). Deux fenêtres : 1 h prouve que ça dure, 5 min que ça dure encore, et l'alerte
  s'éteint quelques minutes après le retour à la normale au lieu d'une heure.
- Les 4xx (erreurs de l'appelant) se suivent dans Grafana, sans alerte. La CPU non plus : une CPU à 90 %
  qui sert dans le SLO n'est pas un incident.
- Pas encore de notification (Alertmanager) : l'état se lit sur la page Alerts de Prometheus.

## 8. Dérive détectée (EX-21)
`velov.monitor` mesure la dérive (Evidently) et l'erreur réelle à H+1 face à la persistance, globale et par station.
```bash
# sur la VM : la base n'écoute que sur 127.0.0.1:5432 ; rôle en lecture seule velov_ro
pip install -r requirements-monitoring.txt
export MONITOR_DATABASE_URL="postgresql+psycopg://velov_ro:<MONITOR_DB_PASSWORD>@127.0.0.1:5432/velov"
python -m velov.monitor --data data/velov_history.csv --out reports/          # code de sortie 1 si alerte
python -m velov.monitor --data data/velov_history.csv --depuis <instant ISO>  # exclut un test de charge passé
```
L'URL de la base passe par une variable d'environnement, pas en argument (visible dans `ps` et l'historique).
`reports/drift.html` (près de 4 Mo) et `reports/monitor.json` ne se commitent pas.

Conduite à tenir (S6 · 24) :
1. **Dérive, erreur stable** (ex. semaine normale : `temperature` dérive à 0,39, ratio 0,72) : pas d'action
   immédiate. Équipe data dans la semaine : saisonnalité ou qualité des données ? Vérifier d'abord les
   contrats S3 (`velov.contract`, tests dbt). Noter la dérive dans la model card.
2. **Ratio global au-dessus de 0,9, ou une station pire que la persistance** (code de sortie 1) : analyser par
   segment (stations en alerte, heures, jours), puis `python -m velov.retrain`. La promotion suit la règle de S4
   (`python -m velov.promote`, décision humaine), puis `./scripts/release.sh`.
3. **Jamais** de réentraînement automatique sur une dérive : si le flux GBFS est cassé, on apprendrait la panne.
4. Une dérive saisonnière attendue se traite en élargissant l'historique d'entraînement (une année),
   pas en réentraînant chaque semaine.

Avant de surveiller, regarder ce que contient la table (un test de charge y écrit des lignes aléatoires) :
`docker compose exec db psql -U velov -c "SELECT model_version, min(observed_at), max(observed_at), count(*) FROM predictions GROUP BY 1;"`

## 9. Sécurité de l'exposition (EX-19)
- **Un seul point d'entrée** : le proxy (80 redirigé vers 443). API, Grafana, Prometheus, MLflow et PostgreSQL
  ne publient leur port que sur `127.0.0.1` de la VM. MLflow depuis le poste : `ssh -L 5000:127.0.0.1:5000 <user>@<ip-vm>`.
- **Secrets hors de git** : `.env`, `certs/` (clé TLS), `secrets/` (empreinte htpasswd) sont dans `.gitignore`,
  et gitleaks tourne en CI. La clé `velov.key` ne quitte jamais la VM (`chmod 600`).
- **Moindre privilège** : `velov_ro` n'a que SELECT sur `predictions`, en transactions lecture seule, et ne
  peut se connecter à aucune autre base (CONNECT retiré à PUBLIC). Grafana et Prometheus tournent avec
  `no-new-privileges` ; le proxy ne garde que les capacités utiles à son démarrage.
- **Proxy** : TLS 1.2 et 1.3, tickets de session désactivés, version de Nginx masquée, en-têtes `nosniff`,
  `SAMEORIGIN`, `no-referrer`, corps limité à 1 Mo, limite de débit par IP (API 100 req/s, au-dessus de la capacité mesurée pour ne jamais couper un test de charge ; Prometheus
  10 req/s, contre l'essai de mots de passe en rafale). Pas de HSTS : ignoré pour une adresse IP, et bloquant
  avec un certificat auto-signé ; à ajouter avec un nom de domaine (S7).
- **Grafana** : cookies `Secure` et `SameSite=strict`, ni inscription ni accès anonyme, version masquée sans
  connexion, pas de snapshots publics, aucun appel sortant.
- **Rotation** : changer le mot de passe dans `.env`, puis `./scripts/make_htpasswd.sh` et
  `docker compose exec proxy nginx -s reload` (Prometheus), ou `./scripts/make_ro_role.sh` (velov_ro).
  Le mot de passe admin de Grafana se change dans son interface : la variable ne sert qu'à la première
  initialisation du volume.
- **Clé d'API (TP8)** : `POST /v1/predict*` exigent l'en-tête `X-API-Key` ; la valeur est dans le `.env`
  de la VM (jamais dans git) et l'API refuse de démarrer sans elle. Une clé par environnement (VM, cloud).
  Fuite : section 10.

## 10. Incident clé divulguée (TP8)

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

## 11. Contacts et escalade
- Binôme b11 : Kieu Minh Dung et Lilia Quispe (prévenir l'autre membre avant toute action sur la VM ou AWS).
- Enseignant : compte AWS du cours (accès, budget, SCP), VM de l'école (réseau, redémarrage).
- Compromission d'un accès AWS : désactiver la clé d'accès IAM concernée, puis prévenir l'enseignant.

## Annexe A. Mesures locales du TP5 (configurations w1 / w2)

### A.1 Périmètre

L'API prédit la disponibilité des vélos à H+1. L'image embarque le modèle et ses
métadonnées ; PostgreSQL journalise les prédictions. MLflow n'est pas nécessaire
au serving et reste arrêté pendant les mesures TP5.

Ce runbook concerne les mesures **locales Windows/WSL2 et Docker Desktop**, avec
8 CPU visibles et 7,61 Gio de RAM Docker. La capacité n'a pas été validée sur VM.
Consulter les [protocoles et résultats TP5](../README.md#performance-tp5).
Exécuter les commandes depuis la racine du dépôt avec le contexte Docker local.
Prérequis : `.env` contenant `POSTGRES_PASSWORD` et image avec un modèle valide.

### A.2 Démarrer, arrêter et changer de configuration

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

### A.3 SLO et capacité mesurée (EX-16)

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

### A.4 Surveillance et actions près du plafond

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
- Si la dégradation suit le passage à w2, revenir à w1 avec les commandes de
  l'annexe A.2, puis vérifier `/ready` et une prédiction. Garder modèle et DB inchangés.

Le principal coût mesuré parmi les quatre étapes de `_predict()` est la prédiction
(p50 4,373 ms), suivie des features (2,869 ms). Ce microbenchmark exclut HTTP et DB :
il ne prouve pas à lui seul la cause de toute la saturation du service.

### A.5 Incidents

| Symptôme | Diagnostic | Action |
|---|---|---|
| `/ready` renvoie 503 | Lire les logs API, vérifier modèle, metadata et versions | Restaurer un couple modèle/metadata valide et reconstruire l'image si nécessaire |
| Conteneur arrêté ou redémarrages | `docker compose ps -a` et logs | Corriger la cause, relancer et vérifier `/ready` |
| Latence élevée sans erreur HTTP | Examiner p95, CPU, RAM, charge DB | Appliquer l'annexe A.4 ; HTTP 200 seul ne prouve pas le respect du SLO |
| Erreur de journalisation | Logs API/DB et santé de `db` | Rétablir PostgreSQL ; l'API peut prédire malgré des traces manquantes |

### A.6 Refaire les mesures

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
