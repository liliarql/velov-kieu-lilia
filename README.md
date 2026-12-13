# velov-mlops

Projet fil rouge du cours **Industrialisation de l'IA dans le Cloud** (M2 Data Engineering / IA).

Objectif métier : prédire, pour chaque station Vélo'v, le nombre de vélos disponibles **dans une heure**,
et servir cette prédiction via une API fiable, conteneurisée, puis déployée (on-premise et cloud).

## Progression par session

Chaque étape du cours correspond à un tag git. Absent ou bloqué : repartez du tag de fin de la session précédente.

| Tag | Contenu |
|---|---|
| `s1-start` | Données simulées, features, entraînement. API à compléter (TP1) |
| `s1-end` | Modèle v0 servi par FastAPI, tests pytest |
| `s2-end` | Image Docker multi-stage, compose API + PostgreSQL, journalisation des prédictions |
| `s3-end` | Pipeline : collecte bronze, dbt silver et gold sur DuckDB, contrat Pandera, flow Prefect |
| `s4-end` | Suivi MLflow, registre (alias champion / challenger), promotion, export, CI GitHub Actions |
| `s5-end` | Test de charge Locust, décomposition de la latence, export ONNX vérifié, quantization de DistilBERT |

```bash
git checkout s1-end          # récupérer l'état de fin de S1
git checkout -b mon-binome   # travailler sur sa propre branche
```

Rendus du binôme b11 (Kieu Minh Dung, Lilia Quispe) sur ce fork :

| Rendu | Référence | Contenu |
|---|---|---|
| TP1 | branche `tp1-lilia` | API FastAPI du modèle v0, Dockerfile |
| TP2 | branche `tp2-minh-dung` | API conteneurisée, prédictions journalisées dans PostgreSQL |
| TP3 | tag `tp3`, branches `tp3-lilia`, `tp3-minh-dung` | Pipeline de données du projet (bronze, dbt, contrat) |
| TP4 | branches `tp4`, `tp4-lilia` | Suivi MLflow, registre, promotion, CI |
| TP5 | branche `tp5`, tag `tp5-lilia` | Mesures de saturation, diagnostic du goulot, workers (section « Performance ») |
| TP6 | tag `tp6-rendu-lilia`, branches `tp6`, `tp6-lilia` | Proxy HTTPS, métriques et alertes Prometheus, tableau de bord Grafana, dérive, extension (section « Exploitation et monitoring ») |
| TP7 | tag `tp7`, branches `tp7-lilia-infra`, `tp7-lilia-locust` | API sur AWS Fargate en Terraform, coûts, ADR 0003 (section « Déploiement AWS ») |
| TP8 | branche `tp8`, tag `tp8` (travail sur `tp8-lilia` et `tp8-minh-dung`) | Clé d'API, Secrets Manager, IAM et bucket, ADR 0004, teardown (section « Sécurité ») |

La branche TP8 contient l'historique de toutes ces branches et de tous ces tags. Le code des TP1 à TP4
a été remplacé par la référence commune `s4-end` du cours ; leurs documents propres sont conservés dans
[docs/historique](docs/historique/README.md).

## Démarrage rapide

Prérequis : Python 3.11+ (3.12 recommandé), git, Docker Desktop ou Docker Engine.

```bash
python -m venv .venv
source .venv/bin/activate            # Windows : .venv\Scripts\activate
pip install -r requirements-dev.txt
pip install -e .                     # rend le package velov importable

python -m velov.data                 # génère data/velov_history.csv (simulateur, seed fixe)
python -m velov.train                # entraîne et écrit models/model.joblib + models/metadata.json
python -m velov.train --mlflow       # idem + run tracé dans MLflow (voir « MLflow (S4) »)
pytest                               # tests
uvicorn velov.api.main:app --reload  # API sur http://127.0.0.1:8000/docs (--reload : en dev uniquement)
```

Exemple d'appel (les routes `/v1/predict*` exigent la clé d'API, voir `.env.example`) :

```bash
export API_KEY=$(openssl rand -hex 32)   # à fixer AVANT de lancer uvicorn : sans clé, l'API ne démarre pas
curl -X POST http://127.0.0.1:8000/v1/predict \
  -H "X-API-Key: $API_KEY" \
  -H "Content-Type: application/json" \
  -d '{"station_id": 3, "timestamp": "2026-10-06T08:00:00+02:00", "capacity": 20,
       "bikes_available": 12, "temperature": 14.5, "is_raining": false}'
```

Le `timestamp` doit porter un fuseau (`+02:00`, `Z`...) : sans fuseau, l'API répond 422.
Les instants sont renvoyés et journalisés en UTC (`"target_timestamp": "2026-10-06T07:00:00Z"`).

## Exigences du projet

Le service doit respecter les exigences de [docs/exigences.md](docs/exigences.md), de S1 à S9.
Chaque rendu indique celles qu'il couvre et comment le vérifier.

## Docker (S2)

```bash
python -m velov.data && python -m velov.train   # l'image embarque models/ : il doit exister
docker build -t velov-api:0.1.0 .
docker run --rm -p 8000:8000 velov-api:0.1.0

cp .env.example .env                            # puis changer POSTGRES_PASSWORD
docker compose up --build -d
docker compose logs -f api
docker compose down                             # -v pour supprimer aussi le volume Postgres
```

## Pipeline de données (S3)

```bash
python -m velov.ingest --replay data/fixtures     # bronze de démonstration (48 h, 20 stations)
python -m velov.ingest                            # ou un instantané du vrai flux de la Métropole
cd velov_dbt && dbt build --profiles-dir . && cd ..   # silver et gold, tests et contrat
python -m velov.contract                          # contrat Pandera sur la table gold
python -m velov.train --data data/velov.duckdb --test-days 1
python -m velov.flow                              # les trois étapes orchestrées par Prefect
```

dbt est le seul écrivain de `data/velov.duckdb` : le reste ouvre la base en lecture seule.
Collecte continue sur la VM : voir l'en-tête de `src/velov/ingest.py` (crontab, toutes les 5 minutes).

## MLflow (S4)

```bash
# même PostgreSQL que l'API (service db), base dédiée "mlflow" ; aucun nouveau secret
docker compose -f compose.yaml -f compose.mlflow.yaml up -d --build  # http://<ip-vm>:5000
export MLFLOW_TRACKING_URI=http://127.0.0.1:5000    # sans serveur : sqlite:///mlflow.db

python -m velov.train --version 0.1.0 --register    # run tracé + version "challenger"
python -m velov.promote                             # décision, sans rien changer
python -m velov.promote --apply                     # déplace l'alias "champion" si la règle est remplie
python -m velov.export --alias champion --out models/
./scripts/release.sh                                # sur la VM : export, build, redémarrage de l'API
```

La règle de promotion et la livraison du modèle sont justifiées dans `src/velov/promote.py`
et `docs/adr/0002-livraison-du-modele.md`. La CI est dans `.github/workflows/ci.yml`.

## Serving sous charge et optimisation (S5)

```bash
# depuis le POSTE, vers l'API sur la VM (jamais depuis la machine qui sert l'API)
pip install -r requirements-loadtest.txt
export API_KEY=<clé de l'API visée>              # depuis le TP8, sinon Locust ne mesure que des 401
./loadtest/paliers.sh http://<ip-vm>:8000 w1      # échauffement, puis 10, 25, 50, 100, 150 usagers
python loadtest/summary.py results/w1 --markdown  # p50, p95, p99, débit, erreurs, capacité sous le SLO

# où passe le temps d'une prédiction (sans réseau)
python scripts/bench_predict.py --n 500 --batch 1 100 1000

# même modèle en ONNX : export refusé si une prédiction s'écarte de plus de 0,001 vélo
pip install -r requirements-optim.txt
python -m velov.export_onnx
MODEL_FORMAT=onnx uvicorn velov.api.main:app --host 0.0.0.0 --port 8000

# TP5a, en local : DistilBERT float32 contre int8 (taille, latence, précision sur SST-2)
python scripts/bench_quantization.py
```

SLO, capacité mesurée et critères de retour arrière : `docs/runbook.md` (EX-16, EX-18).
Choix du moteur d'inférence et son triplet mesuré : `docs/adr/0005-moteur-inference.md` (EX-17).

## Performance (TP5)

Le [runbook TP5](docs/runbook.md) précise le SLO, la capacité mesurée, les seuils
de préalerte proposés et les commandes de retour à la configuration w1 (EX-16).

### Protocole de mesure locale

Le TP5 part du tag `s4-end`, sur la branche `tp5`. La VM étant indisponible,
les mesures sont réalisées sur un poste Windows avec Ubuntu sous WSL et Docker Desktop.
L'API et Locust fonctionnent sur le même poste. Locust est installé dans l'environnement
Python du poste, hors de l'image de serving.

La configuration de référence à vérifier avant les paliers est : **1 worker Uvicorn,
quota CPU de l'API limité à 1 cœur**, API accessible sur `http://localhost:8000`.
La journalisation PostgreSQL reste activée. MLflow et les services inutiles doivent être
arrêtés pendant les mesures. Le poste reste sur secteur et les applications lourdes sont fermées.
Le quota CPU limite le temps processeur disponible ; il ne réserve pas un cœur exclusif.

| Élément du protocole | Valeur relevée |
|---|---|
| Processeur physique / RAM du poste | Non relevés ; les ressources WSL/Docker sont détaillées ci-dessous |
| CPU visibles depuis WSL (`os.cpu_count()`) | 8 processeurs logiques |
| Ressources CPU / RAM disponibles pour Docker Desktop | 8 CPU ; 8 165 916 672 octets de RAM (environ 7,61 Gio) |
| Version de Python du poste | 3.14.4 |
| Versions Docker client / serveur et Compose | Client et Engine 29.7.2 ; Docker Desktop 4.87.0 ; Compose v5.4.0 ; linux/amd64 ; contexte `default` |
| Version de Locust | 2.47.0, dans le venv WSL (Python 3.14.4) |
| Commit de base et état du dépôt lors du relevé | `84fcfa6b735ebe32206073ec92efa0e0c517869a` (`s4-end`) ; modifications locales non commitées, détaillées ci-dessous |
| Date et heure UTC | Relevé initial : 2026-11-17 à 11:06:29 UTC ; début w1-sans-mlflow : 11:36:08 UTC ; début w2 : 13:06:09 UTC le même jour (fichiers `protocole.txt`) |
| Version Python de l'image API | 3.14.10 ; modèle entraîné avec Python 3.14.4 |
| Version du modèle / SHA-256 de l'artefact | `0.1.0` ; `2efec564ec67fd4473e5794a0ef3ffecc94877ab650cf9911a0c8f45effa488c` |
| Source des données du modèle | CSV `data/velov_history.csv` du simulateur ; période des exemples : du 2026-05-31 22:00 UTC au 2026-08-29 20:00 UTC ; 36 460 exemples train et 6 720 test |

Au relevé initial, les fichiers modifiés étaient `README.md`, `docs/exigences.md` et
`pyproject.toml`. Les fichiers S5 ajoutés à l'index étaient `loadtest/locustfile.py`,
`loadtest/paliers.sh`, `loadtest/summary.py`, `exercices/s5_audit/locustfile_ia.py`,
`requirements-loadtest.txt` et `requirements-quantization.txt`. Les éléments non suivis
étaient `enonces/`, `payload.json` et `velov_dbt/.user.yml`. Le SHA seul ne représente
donc pas l'ensemble de cet état de travail ; le commit final des mesures sera à indiquer.

Le modèle a été entraîné le 2026-11-17 à 10:50:28 UTC avec scikit-learn 1.9.1,
pandas 3.0.2 et NumPy 2.4.6 (versions enregistrées dans ses métadonnées).
Sa MAE test est de 1,339 vélo, contre 1,879 pour la persistance.

Commandes de relevé, depuis la racine et avec l'environnement Python activé :

```bash
python -c "import os; print('CPU visibles:', os.cpu_count())"
python --version
docker version
docker compose version
locust --version
git rev-parse HEAD
git status --short
date -u
docker info --format 'CPU Docker={{.NCPU}} RAM Docker={{.MemTotal}} octets'
docker compose exec -T api python --version
docker inspect --format '{{.HostConfig.NanoCpus}}' "$(docker compose ps -q api)"
curl -i http://localhost:8000/ready
curl -s http://localhost:8000/v1/model
```

Pour la configuration de référence, `NanoCpus` doit valoir `1000000000`.
Le nombre de CPU visibles dans WSL ne remplace pas le relevé des ressources Docker.

### Vérification initiale

Avant la courbe de saturation, vérifier `/ready` et `/v1/predict` (HTTP 200),
puis exécuter un essai de 10 usagers pendant une minute :

```bash
locust -f loadtest/locustfile.py --host http://localhost:8000 \
  --headless -u 10 -r 10 -t 1m --only-summary
```

Résultats à reporter depuis les sorties réelles :

| Vérification | Résultat observé |
|---|---|
| `/ready` : HTTP 200 et en-tête `X-Process-Time-Ms` | HTTP 200 ; version `0.1.0` ; 0,77 ms sur un appel isolé (ne constitue pas une mesure du p95) |
| `/v1/predict` : HTTP 200 et réponse valide | Le 2026-11-17 à 11:13:44 UTC : HTTP 200 ; station 3 ; prédiction 11,33 vélos ; cible `2026-10-06T07:00:00Z` ; modèle `0.1.0` ; `X-Process-Time-Ms: 24.70` sur un appel isolé |
| API : 1 worker et quota CPU de 1 cœur | `NanoCpus=1000000000` ; commande inspectée : `uvicorn velov.api.main:app --host 0.0.0.0 --port 8000` (1 worker par défaut, sans option `--workers`) |
| Essai Locust : requêtes, débit et taux d'erreurs | 10 usagers, durée configurée 60 s ; 597 requêtes au total, aucune erreur ; `/v1/predict` : 547 requêtes, 9,21 req/s, 0 % d'erreurs ; code de sortie 0 |

Essai initial du 2026-11-17, de 12:19:06 à 12:20:06 (horodatage des logs Locust,
sans indication explicite du fuseau). Les percentiles ci-dessous sont les approximations
fournies par Locust ; les latences sont exprimées en millisecondes.

| Route | Requêtes | Erreurs | Débit (req/s) | Moyenne (ms) | p50 (ms) | p95 (ms) | p99 (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `POST /v1/predict` | 547 | 0 % | 9,21 | 20 | 14 | 37 | 210 |
| `GET /health` | 50 | 0 % | 0,84 | 3 | 3 | 7 | 17 |

L'essai initial satisfait le critère de 0 % d'erreurs. Le p95 de `/v1/predict`
est de 37 ms, inférieur au SLO visé de 200 ms pour cette charge de 10 usagers.
Ce premier essai ne détermine pas la capacité maximale : celle-ci sera estimée avec
les cinq paliers après un échauffement séparé. Les statistiques agrégées (10,05 req/s)
mélangent santé et prédiction ; elles ne sont pas utilisées comme débit de prédiction.
Le p99 reste indicatif sur cet échantillon de 547 prédictions.

L'appel unitaire de prédiction utilise le payload d'exemple (station 3, instant
`2026-10-06T08:00:00+02:00`, capacité 20, 12 vélos disponibles, température 14,5 °C,
sans pluie). La cible renvoyée correspond bien à H+1, en UTC. Les 24,70 ms relevées
sur cet appel ne constituent ni un percentile ni une validation du SLO sous charge.

### Courbe de saturation : configuration w1

La campagne retenue est `results/w1-sans-mlflow/`, relancée après l'arrêt de MLflow.
La première campagne `results/w1/`, avec MLflow actif, reste exploratoire.
Le protocole utilise un échauffement séparé de 1 minute, puis cinq paliers de
2 minutes : 10, 25, 50, 100 et 150 usagers. Configuration : 1 worker, quota de 1 CPU.
Le SLO visé est un p95 inférieur ou égal à **200 ms** sur `/v1/predict`.

Résultats de `python loadtest/summary.py results/w1-sans-mlflow --markdown`,
pour la route `/v1/predict` uniquement :

| Usagers | Requêtes | Erreurs | Débit (req/s) | p50 (ms) | p95 (ms) | p99 (ms) | SLO p95 |
|---|---:|---:|---:|---:|---:|---:|---|
| 10 | 1 074 | 0 % | 9,0 | 16 | 50 | 130 | Respecté |
| 25 | 2 589 | 0 % | 21,7 | 19 | 100 | 240 | Respecté |
| 50 | 4 299 | 0 % | 36,1 | 170 | 800 | 1 200 | Dépassé |
| 100 | 4 870 | 0 % | 40,9 | 1 300 | 1 800 | 2 100 | Dépassé |
| 150 | 5 058 | 0 % | 42,5 | 2 200 | 2 700 | 3 100 | Dépassé |

Le meilleur débit observé sous le SLO est **21,7 req/s à 25 usagers**.
Le premier palier hors SLO est celui de **50 usagers** : le p95 passe de 100 à
800 ms. Le seuil de franchissement se situe donc entre ces deux niveaux de charge,
sans mesure intermédiaire pour le préciser. À 150 usagers, le débit atteint
42,5 req/s, mais avec un p95 de 2 700 ms : ce débit ne constitue pas une capacité
respectant le SLO. Aucune erreur HTTP n'est relevée, malgré la dégradation de latence.
Les p99 sont indicatifs : chaque palier compte moins de 10 000 prédictions.

### Comparaison w1 / w2

La campagne `results/w2/` utilise les mêmes cinq paliers, durées et échauffement,
avec 2 workers et un quota de 2 CPU. La commande de lancement est :

```bash
docker compose -f compose.yaml -f compose.workers.yaml up -d api
docker update --cpus 2 "$(docker compose ps -q api)"
bash loadtest/paliers.sh http://localhost:8000 w2
python loadtest/summary.py results/w2 --markdown
```

Résultats w2 pour `/v1/predict` :

| Usagers | Requêtes | Erreurs | Débit (req/s) | p50 (ms) | p95 (ms) | p99 (ms) | SLO p95 |
|---|---:|---:|---:|---:|---:|---:|---|
| 10 | 1 078 | 0 % | 9,1 | 16 | 41 | 93 | Respecté |
| 25 | 2 585 | 0 % | 21,7 | 17 | 91 | 200 | Respecté |
| 50 | 4 606 | 0 % | 38,7 | 66 | 670 | 1 200 | Dépassé |
| 100 | 4 873 | 0 % | 40,9 | 1 400 | 2 100 | 2 800 | Dépassé |
| 150 | 4 726 | 0 % | 39,7 | 2 500 | 3 500 | 3 900 | Dépassé |

Comparaison à charge identique (débits arrondis à une décimale) :

| Usagers | w1 req/s | w2 req/s | w1 p95 (ms) | w2 p95 (ms) |
|---|---:|---:|---:|---:|
| 10 | 9,0 | 9,1 | 50 | 41 |
| 25 | 21,7 | 21,7 | 100 | 91 |
| 50 | 36,1 | 38,7 | 800 | 670 |
| 100 | 40,9 | 40,9 | 1 800 | 2 100 |
| 150 | 42,5 | 39,7 | 2 700 | 3 500 |

![Débit et p95 selon le nombre d'usagers, configurations w1 et w2](docs/figures/tp5-saturation.png)

**Le débit ne double pas avec deux workers et deux CPU sur ce poste.** Le meilleur
débit observé sous le SLO reste voisin de 21,7 req/s à 25 usagers dans les deux
configurations. À 50 usagers, w2 améliore le débit d'environ 7,2 %, mais dépasse
toujours le SLO. À 150 usagers, le débit diminue d'environ 6,6 % et le p95 augmente
de 2 700 à 3 500 ms. Le pic de débit observé sur l'ensemble des paliers est de
42,5 req/s en w1 contre 40,9 req/s en w2 ; ces pics ne respectent pas le SLO.
Il s'agit d'une campagne par configuration, sans estimation de variabilité : ces
résultats ne suffisent pas à attribuer une cause interne à l'absence de gain.

### Diagnostic du goulot (étape 3)

Le script [scripts/bench_predict.py](scripts/bench_predict.py) reproduit les quatre
étapes de `_predict()` : DataFrame, features, prédiction avec clipping, construction
des réponses. Il vérifie l'égalité des réponses avec `_predict()`, charge le modèle
une seule fois et exclut 20 itérations d'échauffement par taille de lot. Les mesures
utilisent `perf_counter`, avec 500 répétitions et un thread de calcul natif.
`model.predict` est également chronométré séparément, features déjà préparées.
Le payload est répété à l'identique : ce microbenchmark contrôlé ne remplace pas
le trafic varié de Locust. Les percentiles du total sont calculés sur les durées
totales observées, sans additionner les percentiles des étapes.

À exécuter sur le poste des mesures, sans test de charge simultané :

```bash
python scripts/bench_predict.py --n 500 --out results/bench-predict-unit.json
python scripts/bench_predict.py --n 500 --batch 1 100 1000 \
  --out results/bench-predict-batches.json
curl -s -o /dev/null -D - -X POST http://localhost:8000/v1/predict \
  -H 'Content-Type: application/json' -d @payload.json
```

Résultats enregistrés sur `DESKTOP-9U0UV4H`, WSL2, Python 3.14.4, avec un thread
natif, 500 répétitions mesurées et 20 itérations d'échauffement exclues. Le SHA-256
du modèle correspond à celui de la section protocole. Ces microbenchmarks sont
exécutés dans le venv WSL, hors conteneur : la limite CPU Docker ne s'y applique pas.

Mesure unitaire commencée le 2026-11-17 à 13:39:36 UTC
(`results/bench-predict-unit.json`) :

| Étape, 1 ligne | p50 (ms) | p95 (ms) |
|---|---:|---:|
| Construction du DataFrame | 0,531 | 0,753 |
| Calcul et sélection des features | 2,869 | 3,752 |
| Pipeline predict + clipping | 4,373 | 5,635 |
| Construction des réponses | 0,041 | 0,063 |
| Total des quatre étapes | 7,865 | 10,151 |
| `model.predict` seul, mesure séparée | 4,213 | 6,281 |

**Le principal poste de coût parmi les quatre étapes est le pipeline de prédiction** :
son p50 est de 4,373 ms, devant le calcul des features (2,869 ms).
Le pipeline inclut le prétraitement scikit-learn, pas uniquement le régresseur.
Cette observation précise le coût de `_predict()` ; elle n'explique pas à elle seule
toute la saturation HTTP, qui inclut aussi la journalisation PostgreSQL.

Mesure des lots commencée à 13:39:44 UTC (`results/bench-predict-batches.json`),
avec features préparées hors chronométrage pour `model.predict` seul :

| Lignes | Predict seul p50 (ms/lot) | Predict seul p95 (ms/lot) | Total quatre étapes p50 (ms/lot) | Total p95 (ms/lot) |
|---|---:|---:|---:|---:|
| 1 | 5,709 | 11,120 | 9,182 | 37,337 |
| 100 | 5,423 | 9,453 | 10,431 | 17,489 |
| 1 000 | 12,500 | 26,954 | 22,084 | 46,038 |

Le temps par lot augmente bien moins que le nombre de lignes : le coût médian de
`model.predict` par ligne passe d'environ 5,709 ms à 0,054 ms (100 lignes) puis
0,013 ms (1 000 lignes). Cela montre un amortissement des coûts fixes sur cette
entrée répétée ; ce n'est pas une mesure du débit HTTP d'un service de batching.
Les deux mesures indépendantes à une ligne diffèrent (total p50 : 7,865 contre
9,182 ms), et le p95 varie davantage : les résultats dépendent aussi des conditions
d'exécution du poste. Le léger avantage médian du lot de 100 sur celui de 1 ne
suffit pas à conclure qu'un lot plus grand est intrinsèquement plus rapide.

Comparaison demandée avec le temps HTTP interne : le p50 Locust w1 à 10 usagers
est de **16 ms**, contre **24,70 ms** pour l'appel isolé `/v1/predict` relevé à
11:13:44 UTC en configuration initiale 1 worker / 1 CPU, soit un écart arithmétique
de **−8,70 ms** (Locust moins en-tête). Ce sont deux observations différentes,
pas des mesures appariées : cet écart négatif ne représente donc pas un coût réseau.
Le script exclut réseau, validation initiale, sérialisation JSON et journalisation
PostgreSQL ; l'en-tête HTTP couvre un autre périmètre. Les appels HTTP isolés ne
permettent pas de quantifier à eux seuls le coût réseau ou la latence sous saturation.

### Ressources observées : configuration w2

Configuration annoncée pour w2 : 2 workers sur un quota de 2 CPU. Les deux captures
de `docker stats --no-stream` ont été prises aux paliers de 100 puis 150 usagers.
Ce sont des relevés ponctuels, pas des moyennes sur les paliers.

| Usagers | CPU API | Mémoire API | CPU PostgreSQL | Mémoire PostgreSQL | CPU Locust |
|---|---:|---:|---:|---:|---|
| 100 | 197,90 % | 477,6 MiB | 2,61 % | 47,95 MiB | Non relevé |
| 150 | 199,13 % | 480,1 MiB | 3,05 % | 46,66 MiB | Non relevé |

L'API utilise presque l'équivalent de ses deux CPU disponibles lors de ces deux
observations. Cela indique une saturation de son quota CPU à forte charge, sans
identifier à lui seul l'étape interne responsable. La mémoire de l'API est proche
de 480 MiB. La limite mémoire affichée par Docker est de 7,605 GiB.

Le suivi `top` ayant été lancé trop tard pour la campagne w2 initiale, une campagne
complémentaire `w2-verification` a repris les paliers de 100 et 150 usagers avec
un échauffement séparé. Les captures montrent les processus Locust suivants :

| Usagers | PID Locust | CPU Locust observé | Comparaison au seuil de 90 % |
|---|---:|---:|---|
| 100 | 76815 | 9,0 % | Inférieur au seuil |
| 150 | 77984 | 10,0 % | Inférieur au seuil |

Ces deux relevés ponctuels ne montrent pas de saturation CPU du générateur de
charge aux instants observés. Ils ne constituent ni des moyennes ni des maxima
sur les paliers et ne décrivent pas rétroactivement la campagne w2 initiale.
Les relevés CPU/mémoire de w1 n'ont pas été conservés.

### Vérification avant rendu

Vérification locale du 17 novembre 2026 : Ruff lint et format réussis, ainsi que
les 41 tests de la suite. Commande de tests utilisée :

```bash
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 python -m pytest -p no:locust -q
```

Le plugin pytest fourni par Locust est désactivé pour cette suite applicative ;
les campagnes Locust sont exécutées séparément avec les commandes ci-dessus.
Le contrôle CI du commit final sur le fork reste à effectuer avant de publier le tag `tp5`.

### Campagne parallèle de Lilia (tag `tp5-lilia`)

Deuxième campagne TP5, menée séparément le même jour sur le même poste ; ses fichiers bruts sont
dans `results/tp5-lilia/` (les tableaux ci-dessus restent ceux de `results/w1` et `results/w2`).
Les deux campagnes concluent de la même façon : environ 21 req/s sous le SLO en w1, et un
deuxième worker qui n'apporte pas de capacité sous le SLO sur ce poste.

#### Protocole

- **Mesure locale** : API et Locust sur le même poste (VM indisponible)
- **Poste** : Windows 11, 8 cœurs, Python 3.11.9
- **API** : conteneur Docker, limitée à 1 cœur (`docker update --cpus 1`)
- **Locust** : 2.47.0, sur les cœurs restants
- **Commit** : `84fcfa6` (s4-end), modèle v0.1.0
- **Paliers** : échauffement 1 min (non compté), puis 10 / 25 / 50 / 100 / 150 usagers, 2 min par palier
- **Date** : 2026-11-17

#### Relancer la mesure (local ou VM)

Depuis le poste, dans Git Bash, avec l'environnement virtuel activé (Locust tourne toujours sur le poste) :

```bash
./loadtest/lancer.sh local w1                            # API Docker sur le poste, 1 cœur
API_WORKERS=2 API_CPUS=2 ./loadtest/lancer.sh local w2   # 2 workers, 2 cœurs
./loadtest/lancer.sh vm w1                               # API sur la VM -> results/vm-w1
python scripts/plot_saturation.py results/tp5-lilia/w1 results/tp5-lilia/w2  # courbe
```

La limite de cœurs est écrite dans `compose.loadtest.yaml` (`deploy.resources.limits.cpus`) au lieu du `docker update` manuel.
La cible `vm` envoie le commit courant sur la VM (remote `vm`, branche `loadtest`), y relance l'API, puis lance les mêmes paliers.
Si la VM est injoignable, le script s'arrête : pas de repli silencieux sur le local, chaque protocole indique `cible=local` ou `cible=vm`.

#### Courbe de saturation — 1 worker, 1 cœur (w1)

| usagers | requêtes | erreurs % | débit req/s | p50 ms | p95 ms | p99 ms | SLO p95 |
|---|---|---|---|---|---|---|---|
| 10 | 998 | 0.0 | 8.4 | 64 | 96 | 220 | ok |
| 25 | 2463 | 0.0 | 20.8 | 66 | 200 | 560 | ok |
| 50 | 3399 | 0.0 | 28.6 | 580 | 1300 | 1600 | KO |
| 100 | 3422 | 0.0 | 29.2 | 2100 | 2900 | 4000 | KO |
| 150 | 3820 | 0.0 | 32.2 | 3200 | 4100 | 5400 | KO |

**Capacité sous le SLO** (p95 ≤ 200 ms) : environ **21 req/s** (25 usagers). Le débit plafonne à ~30 req/s au-delà.

#### Courbe de saturation — 2 workers, 2 cœurs (w2)

| usagers | requêtes | erreurs % | débit req/s | p50 ms | p95 ms | p99 ms | SLO p95 |
|---|---|---|---|---|---|---|---|
| 10 | 980 | 0.0 | 8.2 | 79 | 190 | 550 | ok |
| 25 | 2211 | 0.0 | 18.7 | 130 | 690 | 1200 | KO |
| 50 | 2587 | 0.0 | 21.7 | 1200 | 1800 | 2100 | KO |
| 100 | 2289 | 0.0 | 19.2 | 3900 | 5000 | 5600 | KO |
| 150 | 1271 | 0.0 | 17.8 | 6600 | 8400 | 8900 | KO |

**Capacité sous le SLO** : environ **8 req/s** (10 usagers seulement).

#### Courbe de saturation

![Courbe de saturation, campagne tp5-lilia](results/tp5-lilia/saturation.png)

#### Comparaison et conclusion

Ajouter un 2e worker **dégrade** les performances au lieu de les doubler :
- Le débit maximal passe de 32 à 18 req/s (−44 %)
- La capacité sous le SLO passe de 21 à 8 req/s (−62 %)

**Cause probable** : chaque worker fork un process qui charge son propre modèle et ouvre sa propre connexion PostgreSQL. La journalisation synchrone en base (table `predictions`) crée une contention sur le verrou de la base, et l'overhead du multi-process (fork, GIL par process, mémoire doublée) l'emporte sur le gain de parallélisme pour ce niveau de charge.

#### Goulot d'étranglement

Temps mesuré par étape dans `_predict()` (500 itérations, batch=1, échauffement exclu) :

| Étape | p50 (ms) | p95 (ms) |
|---|---|---|
| model_dump (Pydantic) | 0.9 | 1.3 |
| add_features (pandas) | 5.9 | 7.8 |
| predict (sklearn) | 9.7 | 13.1 |
| response (construction) | 0.1 | 0.1 |
| **TOTAL** | **16.6** | **22.3** |

Le **goulot** est `model.predict` (58 % du temps au p50), suivi de `add_features` (36 %).
`X-Process-Time-Ms` pour une requête isolée : ~14 ms. Le p50 Locust à 10 usagers (64 ms) inclut le serveur HTTP et la sérialisation JSON.

Prédire 1 ligne coûte presque autant que 100 (~17 ms vs ~18 ms) : le coût fixe du pipeline domine.

## Exploitation et monitoring sur la VM (S6, TP6)

Un seul point d'entrée, en HTTPS (EX-19) ; le SLO suivi en continu, avec des alertes (EX-20) ; la dérive et
l'erreur réelle du modèle mesurées sur les prédictions journalisées (EX-21).

```bash
# sur la VM : certificat pour son adresse, identifiant de Prometheus, puis la stack complète
./scripts/make_cert.sh 192.168.1.2xx
# dans .env (voir .env.example) : COMPOSE_FILE, PUBLIC_HOST, GRAFANA_ADMIN_PASSWORD,
# PROMETHEUS_WEB_PASSWORD, MONITOR_DB_PASSWORD
./scripts/make_htpasswd.sh
docker compose up -d
./scripts/make_ro_role.sh            # rôle PostgreSQL en lecture seule pour velov.monitor

# depuis le poste : récupérer le certificat (jamais la clé), puis HTTPS seulement
scp <user>@192.168.1.2xx:~/velov-mlops/certs/velov.crt certs/
curl -s --cacert certs/velov.crt https://192.168.1.2xx/ready
#   Grafana    : https://192.168.1.2xx/grafana/     (admin)
#   Prometheus : https://192.168.1.2xx/prometheus/  (authentification basique)

# rejouer une semaine (normal, froid, demenagement), puis surveiller
pip install -r requirements-monitoring.txt
export API_KEY=<clé du .env de la VM>   # depuis le TP8 : velov.replay envoie X-API-Key
python -m velov.replay --url https://192.168.1.2xx --cacert certs/velov.crt --scenario normal
export MONITOR_DATABASE_URL="postgresql+psycopg://velov_ro:<MONITOR_DB_PASSWORD>@127.0.0.1:5432/velov"   # sur la VM
python -m velov.monitor --data data/velov_history.csv --out reports/     # code de sortie 1 si alerte
```

| Pièce | Fichier |
|---|---|
| Proxy TLS, Grafana sous `/grafana/`, Prometheus sous `/prometheus/` (authentifié) | `docker/nginx/velov.conf`, `compose.monitoring.yaml` |
| Métriques de l'API (seau à 0,2 s pour le SLI, `velov_model_info`) | `src/velov/api/main.py`, `tests/test_metrics.py` |
| SLI, LatenceHorsSLO, LatenceBurnRate, Erreurs5xx, ApiInjoignable | `docker/prometheus/alerts.yml` |
| Tableau de bord (débit, 5xx, SLI, modèle servi), provisionné | `docker/grafana/dashboards/velov.json` |
| Dérive (Evidently) et MAE face à la persistance, globale et par station | `src/velov/monitor.py`, `tests/test_monitor.py` |
| Conduite à tenir : alertes, dérive, sécurité | `docs/runbook.md` (sections 3, 7, 8, 9 ; clé d'API : 10) |
| Lecture des semaines rejouées, seuils | `docs/model_card.md` (section 8) |

### Mesures en local (2026-11-20, VM injoignable)
Stack complète sur le poste (Windows 11, Docker Desktop, Compose 2.7), certificat pour `127.0.0.1`.

- **Proxy** : 301, 60, 200, 404, 502 pour les cinq appels de S6 · 09 ; ports 8000, 3000, 9090, 5000 et 5432
  refusés depuis l'adresse réseau du poste, 443 accepté ; Prometheus 401 sans identifiant.
- **Prometheus** : cible `velov-api` UP ; `promtool check rules` : 7 règles valides ; SLI 0,98 sous charge
  légère, 0,66 sous Locust à 10 usagers (toute la stack sur un poste) ; API arrêtée : ApiInjoignable `firing`.
- **Grafana** : tableau dans le dossier Velov, revenu après suppression du volume `grafanadata`.
- **Semaines rejouées** (même modèle 0.1.0, 3 340 prédictions jugées par semaine) :

| Semaine | Colonnes en dérive (score) | MAE | Persist. | Ratio | Alerte |
|---|---|---|---|---|---|
| Normale | temperature (0,39) | 1,309 | 1,821 | 0,72 | non |
| Froid, −15 °C | temperature (4,46) | 1,419 | 1,821 | 0,78 | non |
| Déménagement | temperature, bikes_available (0,25), occupancy_rate (0,30), predicted_bikes (0,26) | 1,584 | 1,818 | 0,87 | stations 2, 5, 8, 11, 14, 17, 20 |

Points relevés :
- Docker Compose 2.7 **ignore `ports: !reset []`** sans erreur (il faut 2.24) : le port 8000 restait ouvert sur
  toutes les interfaces. `compose.yaml` publie donc l'API sur `127.0.0.1` seulement, quelle que soit la version.
- La table `predictions` contenait 26 516 lignes aléatoires des tests de charge de S5, sur les mêmes dates
  que la semaine rejouée : `velov.monitor --depuis <début du rejeu>` les exclut sans les effacer.

Le navigateur affiche « Non sécurisé » sur `https://<ip-vm>` : le certificat est signé par
lui-même, pas par une autorité reconnue. La connexion est bien chiffrée ; c'est l'identité du
serveur qui n'est pas garantie. `curl --cacert certs/velov.crt` la vérifie.

## Déploiement AWS (TP7)

L'image de l'API tourne sur **AWS Fargate** (service ECS à une tâche, 0,5 vCPU / 1 Go), avec le
modèle lu sur S3 (`MODEL_URI`). Toute l'infrastructure est décrite en **Terraform** dans `infra/`,
état partagé chiffré dans S3 (`velov-tfstate-b11`, verrou `use_lockfile`).

| Élément | Valeur |
|---|---|
| Région | `eu-north-1` (seule région autorisée sur ce compte ; `eu-west-3` bloquée par l'organisation) |
| Image | ECR `velov-api-b11`, tags immuables = commit court qui l'a construite |
| Modèle | `s3://velov-models-b11/models/v3` : champion v3 du registre MLflow, empreinte vérifiée au chargement |
| Réseau | VPC par défaut, IP publique, port 8000 ouvert aux seules IP de `allowed_cidrs` (en /32) |
| Rôles | `velov-exec-b11` (ECR, journaux, secret) et `velov-task-b11` (lecture de `models/` seulement) |
| Journaux | CloudWatch `/velov/b11`, conservés 7 jours |
| Coût | ≈ 24 $/mois en continu, surtout les heures allumées : voir [docs/couts.md](docs/couts.md) |
| Décision | Fargate plutôt que Lambda ou un batch : [docs/adr/0003-deploiement-cloud.md](docs/adr/0003-deploiement-cloud.md) |

```bash
cd infra/bootstrap && terraform init && terraform apply && cd ..   # une fois : bucket de l'état (ADR 0006)
# terraform.tfvars (ignoré par git) : binome = "b11", allowed_cidrs = ["<IP de la salle>/32"]
terraform init                                  # -upgrade après un changement de provider
terraform plan -var desired_count=1             # toujours relire le plan avant l'apply
terraform apply -var desired_count=1            # 1 tâche pendant la séance
cd .. && . deploy/env.sh && ./scripts/task_ip.sh   # IP publique de la tâche (change à chaque démarrage)
cd infra && terraform apply                     # fin de séance : desired_count = 0 par défaut
```

Après le teardown du TP8, Terraform reste utilisable : `infra/bootstrap` recrée le bucket d'état, puis
`infra/` recrée toute l'infrastructure, étape 4 du TP8 comprise (versioning et refus hors TLS du bucket
des modèles). `plan` vérifié le 10/12/2026 contre le compte, sans rien créer : 5 puis 21 créations.
Procédure complète (image, modèle, tâche) et teardown par `terraform destroy` :
[deploy/README.md](deploy/README.md), décision : [ADR 0006](docs/adr/0006-infrastructure-terraform.md).

## Sécurité (TP8)

### Étape 1 : aucun secret dans le dépôt ni dans l'image

- `gitleaks git` sur tout l'historique (version 8.30.1, binaire vérifié par SHA-256) : aucune fuite.
  Seule exception déclarée dans `.gitleaksignore` : le faux secret volontaire de l'exercice S2.
- `git ls-files` : aucun `.env`, `.pem`, `.key`, `*.tfvars` ni `*.tfstate` suivi ; `.env.example` est
  commité, `.env` ne l'est pas.
- `docker history --no-trunc` de l'image : aucune couche du projet ne contient de clé, de mot de
  passe ni de jeton. Seule correspondance : `GPG_KEY` de l'image de base `python:3.12-slim`,
  empreinte **publique** de la clé qui signe les sources de Python.
- En CI (`.github/workflows/ci.yml`) : job `secrets` (gitleaks, `fetch-depth: 0`) ; le job `image`
  vérifie en plus 401 / 401 / 200 sur le conteneur et refait le contrôle de `docker history`.

### Étape 2 : l'API refuse les inconnus

`src/velov/api/security.py` : la clé est lue dans l'en-tête `X-API-Key` et comparée à la variable
`API_KEY` en temps constant (`secrets.compare_digest`). Il n'y a pas de valeur par défaut : sans
`API_KEY`, l'API **refuse de démarrer**.

| Route | Clé exigée | Raison |
|---|---|---|
| `POST /v1/predict`, `POST /v1/predict/batch` | oui | calculent et écrivent en base |
| `GET /health`, `GET /ready` | non | sondes du healthcheck Docker et d'ECS |
| `GET /v1/model` | non | métadonnées du modèle servi, sans donnée sensible (à justifier dans l'ADR 0004) |
| `GET /metrics` | non | lu par Prometheus dans le réseau du compose |

```bash
openssl rand -hex 32                    # une clé par environnement, dans .env (jamais dans le dépôt)
curl -H "X-API-Key: $API_KEY" ...       # Locust et velov.replay lisent aussi API_KEY dans l'environnement
```

Tests : `tests/test_security.py` (sans clé 401, mauvaise clé 401, bonne clé 200, batch protégé,
401 avant toute validation du corps, routes publiques sans clé, refus de démarrer sans clé ou
avec une clé vide). Suite complète : 51 tests réussis.

### Étape 3 : la clé dans Secrets Manager

`infra/secrets.tf` crée le secret `velov/b11/api-key`. Sa valeur est tirée par un
`random_password` **éphémère** et envoyée par un attribut **write-only** (`secret_string_wo`) :
elle n'est ni dans le dépôt, ni dans l'image, ni dans le state Terraform, ni dans la définition
de tâche. Celle-ci ne contient que l'ARN (`deploy/ecs/taskdef.json`, bloc `secrets`). Le rôle
d'exécution reçoit la politique `lire-cle-api` (gabarit du cours `deploy/ecs/secret-policy.json`) :
`secretsmanager:GetSecretValue` sur `velov/b11/*` seulement.

```bash
cd infra && terraform init -upgrade && terraform apply -var desired_count=1
aws ecs wait services-stable --cluster velov-b11 --services api   # voir le piège ci-dessous
API_KEY=$(aws secretsmanager get-secret-value --secret-id velov/b11/api-key \
  --query SecretString --output text)                              # dans une variable, jamais dans un fichier
# rotation : terraform apply -var api_key_version=2 -var desired_count=1, puis
# aws ecs update-service --cluster velov-b11 --service api --force-new-deployment
```

Piège rencontré : en passant de 0 à 1 tâche **et** en changeant de révision dans le même apply, ECS
a d'abord démarré une tâche de l'**ancienne** révision (image du TP7, sans clé), qui a répondu 200
sans clé pendant une minute. On ne conclut qu'après `aws ecs wait services-stable`.

### Vérifications du 10/12/2026

| Où | Comment | Sans clé | Mauvaise clé | Bonne clé |
|---|---|---|---|---|
| Conteneur local (image `9b4fb6b`) | `curl` sur le port publié | 401 | 401 | 200 |
| VM, par le proxy en HTTPS | `curl --cacert certs/velov.crt https://192.168.1.227/v1/predict` (11:32 UTC) | 401 | 401 | 200 |
| Fargate, révision `velov-api-b11:3` | `curl http://<IP de la tâche>:8000/v1/predict` (11:21 UTC) | 401 | 401 | 200 |
| CI GitHub Actions | jobs `tests`, `secrets` et `image` sur `tp8-lilia` | réussis | | |

Autres preuves : la révision 3 n'a que `MODEL_URI` et `AWS_REGION` dans `environment`, et `API_KEY`
dans `secrets` (ARN) ; dans le state, `secret_string` est vide et `secret_string_wo` vaut `null` ;
`git grep` de la valeur de la clé ne trouve aucun fichier ; sans `API_KEY`, le conteneur s'arrête
(`RuntimeError: API_KEY absente ou vide`).

Fargate reste en HTTP : la tâche est exposée directement sur son IP, sans load balancer (choix
du TP7). Le cours place le HTTPS dans le cloud en Stretch du TP8 (ALB et certificat ACM, qui
demandent un nom de domaine). Le risque (clé en clair sur le réseau) est limité par le groupe de
sécurité (IP de la salle en /32) et par le teardown du jour même ; cette limite est documentée dans l’[ADR 0004](docs/adr/0004-securite.md).

Étapes 4, 5 et 6 réalisées par Minh Dung : simulation IAM et verrouillage du bucket,
rédaction de l’ADR 0004, du runbook « clé divulguée », de la model card et du suivi
EX-22 à EX-25, puis exécution du teardown le 10/12/2026. Voir les comptes rendus ci-dessous.
Le teardown a été exécuté ; la capture console datée du 14/12 ([docs/teardown.png](docs/teardown.png))
montre zéro ressource taguée `Project=velov`/`Owner=b11`. Détails et écart console / API dans
[le compte rendu](docs/teardown.md).

## TP8 – Étape 4 : Sécurisation IAM et S3

- Date : 10/12/2026
- Binôme : B11
- Région AWS : `eu-north-1`
- Consigne : « rôle de tâche prouvé par un refus, bucket verrouillé ».

### 4.1 – Vérification du principe du moindre privilège

La simulation IAM a été exécutée dans le terminal pour le rôle `velov-task-b11`, avec
les contextes `aws:RequestedRegion=eu-north-1` et `aws:SecureTransport=true`.

| Action simulée | Résultat relevé |
|---|---|
| `s3:GetObject` | `allowed` |
| `s3:PutObject` | `implicitDeny` |
| `s3:DeleteObject` | `implicitDeny` |

Ces résultats montrent que, pour les ressources et le contexte de la simulation, la lecture
est autorisée et l'écriture ainsi que la suppression sont refusées faute d'autorisation.
La [politique du rôle de tâche](deploy/ecs/task-policy.json) limite la lecture des objets
au préfixe `models/*` du bucket du binôme et le listing à ce préfixe.

La première simulation renvoyait `explicitDeny` ; le binôme l'a attribué aux restrictions
AWS Organizations. Après ajout des contextes ci-dessus, les résultats attendus ont été
obtenus sans modification de la politique IAM.

**Validation selon le TP8, slide 6 :** les décisions `allowed`, `implicitDeny`,
`implicitDeny` sont précisément la preuve IAM demandée. Un appel d’écriture réel depuis le
conteneur n’est pas requis. Le refus HTTP est reporté en section 4.3. La commande complète
et la sortie brute du simulateur peuvent compléter la traçabilité, sans ajouter un critère
au Must du sujet.

### 4.2 – Versioning du bucket S3

Bucket : `velov-models-b11`.

Commande de vérification :

```bash
aws s3api get-bucket-versioning --bucket velov-models-b11
```

Résultat relevé dans le terminal :

```json
{
  "Status": "Enabled"
}
```

Le versioning est activé : il permet de conserver les anciennes versions des modèles et
de faciliter leur restauration en cas d'altération. Il ne remplace pas les restrictions d'accès.

### 4.3 – Chiffrement en transit (TLS)

Le [gabarit de politique du bucket](deploy/s3/bucket-policy.json) contient un refus explicite
sur `s3:*`, pour le bucket et ses objets, lorsque `aws:SecureTransport=false`.
Il impose ainsi HTTPS aux accès S3 concernés.

Test exécuté dans le terminal, avec `B=b11` et `AWS_REGION=eu-north-1` :

```bash
aws s3 ls s3://velov-models-$B \
  --endpoint-url http://s3.$AWS_REGION.amazonaws.com
```

Message relevé :

```text
AccessDenied: explicit deny in a resource-based policy
```

Ce refus est cohérent avec le blocage des accès HTTP par la politique du bucket.
Il s'agit d'une preuve distincte des refus IAM simulés en section 4.1.

### 4.4 – Blocage des accès publics et bilan des preuves

Le [code Terraform du bucket](infra/s3.tf) définit les quatre paramètres de Block Public
Access à `true` : `block_public_acls`, `block_public_policy`, `ignore_public_acls` et
`restrict_public_buckets`.

Pour joindre également la preuve de l'état réellement appliqué sur AWS, relever la sortie de :

```bash
aws s3api get-public-access-block --bucket velov-models-b11
aws s3api get-bucket-policy --bucket velov-models-b11 --query Policy --output text
```

Ces deux sorties ne sont pas incluses dans les résultats disponibles ci-dessus.
Le versioning et le refus HTTP sont documentés par les résultats du terminal ; les refus
d'écriture et de suppression du rôle de tâche sont documentés par la simulation IAM.


## TP8 – Étape 5 : Décisions et exploitation de la sécurité

Référence : TP8 slide 7, « écrire ce qu’on a décidé ».

| Livrable | Contenu |
|---|---|
| [ADR 0004](docs/adr/0004-securite.md) | Clé d’API face à OAuth2/mTLS ; Secrets Manager face à Parameter Store ; limites et critères de révision |
| [Runbook : clé divulguée](docs/runbook.md#10-incident-clé-divulguée-tp8) | Symptôme, diagnostic, action, vérification et escalade pour VM et cloud |
| [Model card : limites et données](docs/model_card.md#9-limites-et-données--revue-tp8) | Pas de données personnelles d’abonné dans le pipeline actuel ; changements requis si des trajets sont ajoutés |
| [Exigences EX-22 à EX-25](docs/exigences.md#suivi-tp7tp8--ex-22-à-ex-25) | Liens vers les preuves et distinction entre code, résultats rapportés et vérifications déployées |

Ces documents décrivent la décision et les procédures ; ils ne constituent pas une preuve
supplémentaire de rotation ou de déploiement. La rotation chronométrée est un Should, et le
teardown vérifié par tags reste un Must distinct ; son exécution est décrite à l’étape 6.

IA déclarée : Codex a lu le sujet TP8, le code et les configurations, puis rédigé ces documents
et corrigé l’interprétation du critère de simulation IAM. Les liens et la cohérence avec le
code ont été vérifiés ; aucune nouvelle mesure AWS ni aucun teardown n’a été exécuté pour
cette rédaction. La revue en binôme reste à faire.


## TP8 – Étape 6 : Teardown et vérification

Le teardown réel du binôme B11 a été exécuté le 10/12/2026 dans `eu-north-1`.
Le [compte rendu](docs/teardown.md) détaille les suppressions, l’erreur CLI S3 contournée
avec boto3, les résultats et les contrôles restant à terminer. Les rôles IAM sont absents ;
le contrôle tags doit encore devenir vide après les suppressions asynchrones.
Contrôle refait le 10/12 à 14:53 UTC ([teardown.md](docs/teardown.md)) : plus aucune ressource n'existe ;
il reste 7 entrées d'index de tags pour des ressources supprimées ou INACTIVE.
Après le second teardown du 11/12, l'API de tags ne garde plus le 13/12 que le cluster `velov-b11` INACTIVE.
Capture du 14/12 ([docs/teardown.png](docs/teardown.png)) : la recherche console (Resource Explorer,
`eu-north-1`, `Project=velov` et `Owner=b11`) renvoie zéro ressource.

## Intégration de tous les TP dans la branche TP8

La lignée `tp7` partait du TP6 de Kieu et n'avait pas reçu les compléments TP6 de Lilia. Les deux
membres du binôme ont intégré le tag `tp6-rendu-lilia` en parallèle le 10/12 (Kieu : commit `d600804`,
Lilia : commit `dba5f44`), puis ces deux intégrations ont été fusionnées. Les deux résolutions étaient
identiques pour le code ; ont été retenus : le test ONNX authentifié et la section « Ce qui ferait
changer d'avis » de l'ADR 0004 (Kieu), la model card complète, le runbook avec les mesures du binôme,
les libellés officiels d'EX-22 à EX-25, le schéma C4 et le contrôle du teardown (Lilia).

Ont aussi été rattachés : `tp6-lilia` (fiches d'extension, guide d'étude), `tp7-lilia-locust` (résultats
Locust de Fargate), `tp5-lilia` (campagne TP5 de Lilia, dans `results/tp5-lilia/`), et l'historique des
TP1 à TP4 ([docs/historique](docs/historique/README.md)). Toutes les branches et tous les tags du binôme
sont contenus dans cette branche (`git branch -r --contains` le vérifie). Les résultats TP6 importés sont
ceux rapportés par Lilia le 20/11 ; l'intégration n'a lancé aucune nouvelle mesure ni aucun déploiement.

IA déclarée : Codex (Kieu) et Claude Code (Lilia) ont comparé les historiques, résolu les conflits et
vérifié le code fusionné : tests, Ruff, liens Markdown, gitleaks sur tout l'historique.
Aucun teardown de la VM ni changement de l’alerte budget n’a été effectué.

## Structure

```
src/velov/
  data.py          simulateur de données (remplacé par l'open data en S3, même schéma)
  features.py      features partagées entraînement / API (anti training-serving skew)
  ingest.py        collecte du flux GBFS vers data/bronze, idempotente (S3)
  contract.py      contrat Pandera de la table d'entraînement (S3)
  flow.py          flow Prefect : ingestion, dbt, contrat (S3)
  train.py         entraînement, baseline, paquet model.joblib + metadata.json
  export_onnx.py   export ONNX vérifié ligne à ligne, servi avec MODEL_FORMAT=onnx (S5)
  tracking.py      run MLflow, registre, alias (S4)
  promote.py       règle de promotion challenger / champion (S4)
  export.py        version du registre -> models/ avant le build (S4)
  retrain.py       réentraînement : entraîner, enregistrer, décider (S4)
  replay.py        rejoue une semaine d'observations contre l'API (S6)
  monitor.py       dérive et erreur réelle sur les prédictions journalisées (S6)
  api/main.py      FastAPI : /health, /ready, /v1/model, /v1/predict, /v1/predict/batch, /metrics
  api/schemas.py   contrat d'entrée / sortie (Pydantic)
  api/storage.py   journalisation des prédictions (S2)
  api/model_source.py  modèle local (MODEL_DIR) ou sur S3 (MODEL_URI) (TP7)
  api/security.py  clé d'API X-API-Key, refus de démarrer sans clé (TP8)
tests/             pytest (features, API, sécurité, métriques, monitoring, ONNX, ingestion, contrat, modèle, registre)
.github/workflows/ CI : lint, tests, scan de secrets, image (/ready, 401/200, docker history)
docs/              model card, runbook, exigences, architecture C4, coûts (TP7), teardown (TP8), ADR 0001 à 0006,
                   extension (TP6), historique des TP1 à TP4
infra/             Terraform : ECR, S3, IAM, réseau, journaux, ECS Fargate, secret (TP7, TP8) ;
                   infra/bootstrap : bucket de l'état Terraform (ADR 0006)
deploy/            gabarits AWS du cours : définition de tâche, politiques IAM et S3 (TP7, TP8)
docker/            Nginx (proxy TLS), Prometheus (scrape et alertes), Grafana et son tableau de bord (TP6)
loadtest/          Locust : scénario, paliers, résumé (TP5)
scripts/           release VM, certificat TLS, htpasswd, rôle lecture seule, gabarits, IP de la tâche,
                   teardown AWS, copie d'une version du registre MLflow, benchmarks de latence et de quantization
velov_dbt/         projet dbt : silver (stg_*), gold (station_hourly), tests, contrat (S3)
data/fixtures/     bronze de démonstration, régénérable avec scripts/make_fixtures.py (S3)
exercices/         démo pickle (S1), audit, debug et conformité Docker (S2), audit SQL (S3), audit d'un test de charge (S5)
```

## Usage de l'IA générative

Chaque activité indique son mode : **sans IA**, **IA déclarée** ou **IA imposée**.
En mode IA déclarée, ajoutez dans la description de vos commits ou de votre rendu :
outil utilisé, ce que vous lui avez demandé, ce que vous avez vérifié ou corrigé.

Pour ce TP5, nous avons utilisé Codex pour comprendre les consignes, préparer les commandes Docker et Locust, structurer le README et le runbook en français, générer le script de benchmark et le graphique à partir des résultats CSV.

Nous avons exécuté les tests de charge et les benchmarks sur notre poste. Les tableaux utilisent les mesures réellement obtenues.

Nous avons corrigé le protocole en arrêtant MLflow avant la campagne retenue. Les relevés CPU de Locust effectués ultérieurement ont été distingués de la campagne initiale pour ne pas attribuer des observations à une autre mesure. Nous avons également distingué le temps d’un appel HTTP isolé des percentiles mesurés sous charge.

Le script de benchmark a été vérifié avec Ruff et par comparaison de ses réponses avec celles de _predict(). Les conclusions restent limitées à la configuration locale mesurée.

Pour le TP7 (étapes 3 et 4, partie Lilia), nous avons utilisé Claude Code (Anthropic) pour écrire la partie Terraform de l'étape 3 (`infra/iam.tf`, `logs.tf`, `network.tf`, `ecs.tf`), lancer et lire les commandes AWS, exécuter Locust, récupérer les prix dans la liste de prix publique AWS et rédiger `docs/couts.md` et l'ADR 0003.

Vérifications faites : `terraform validate` et `fmt -check` ; un `terraform plan` relu avant l'apply (11 créations, 0 modification, 0 destruction sur les ressources de l'étape 1-2) ; après l'apply, `runningCount` à 1, `/ready` et `/v1/model` en 200, une prédiction et les journaux de démarrage dans `/velov/b11`. Chaque chiffre de `docs/couts.md` vient soit d'une mesure (Locust, `curl`, `describe-images`, taille réelle des lignes de journal), soit de la liste de prix publiée le 25/11/2026 ; chaque calcul a été refait par script.

Corrections : la région `eu-west-3` de l'énoncé est refusée par une politique de l'organisation sur ce compte, nous sommes passés à `eu-north-1` ; le volume de journaux a d'abord été estimé à 100 octets par requête, puis remplacé par la mesure (93 octets) ; l'ADR indique que Lambda est moins chère que Fargate à faible trafic, au lieu de l'écarter pour son prix. Le premier modèle servi (`models/v0`, entraîné en local, sans référence au registre) a été remplacé par le champion v3 du registre MLflow local du TP4, exporté avec `python -m velov.export --alias champion` (empreinte vérifiée), testé en local avec `MODEL_URI` puis sur Fargate (`/v1/model` affiche `registry.version = 3`). La VM n'étant pas joignable en télétravail, ce champion reste à comparer à celui du registre de la VM.

Pour le TP8 (étapes 1 à 3, partie Lilia, mode IA déclarée), nous avons utilisé Claude Code (Anthropic) pour : écrire `src/velov/api/security.py` et `tests/test_security.py` ; adapter compose, `.env.example`, Locust, `velov.replay` et la CI ; écrire `infra/secrets.tf` ; lancer gitleaks, Docker, Terraform et les commandes AWS ; déployer sur la VM ; rédiger cette section du README.

Vérifications faites : 51 tests et Ruff en local, CI verte ; `terraform plan` relu avant chaque apply (5 créations, 1 modification, 1 destruction, celle de l'ancienne révision de la définition de tâche) ; 401 / 401 / 200 mesurés en local, sur la VM par le proxy HTTPS et sur Fargate ; absence de la clé dans la définition de tâche, dans le state et dans les fichiers suivis.

Corrections : un premier test de la CI contenait une fausse clé écrite en dur, que gitleaks signalait ; elle est maintenant générée à l'exécution. Le contrôle de `docker history` n'avait d'abord aucune exception et aurait échoué sur `GPG_KEY` de l'image de base ; l'exception est désormais documentée. Le premier test sur Fargate (200 sans clé) visait une tâche de l'ancienne révision : refait après `aws ecs wait services-stable`.

Pour le TP8 (étape 4), nous avons utilisé Codex pour relire les éléments IAM/S3 et structurer
le compte rendu (section « TP8 – Étape 4 »). Les résultats ont été relevés dans le terminal par le binôme ;
la mise en forme du README ne constitue pas une nouvelle exécution des tests.

Pour Terraform après le teardown et l'ADR 0006 (Lilia, IA déclarée), nous avons utilisé Claude Code pour
écrire `infra/bootstrap`, reporter l'étape 4 dans `infra/s3.tf` et rédiger l'ADR. Vérifications : `fmt`
et `validate` des deux configurations, puis `plan` contre le compte avec un état local temporaire, qui ne
crée rien (5 et 21 créations prévues). Aucun `apply` n'a été lancé, pour ne pas fausser la preuve du teardown.
