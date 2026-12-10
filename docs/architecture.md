# Architecture : schéma C4 des conteneurs (EX-25)

Niveau 2 du modèle C4 : les conteneurs (applications, bases, services) du système velov-availability,
qui les utilise et comment ils communiquent. État au 10/12/2026 : la VM tourne ; le déploiement AWS
a été démonté au teardown du TP8 (voir [teardown.md](teardown.md)), il est décrit tel qu'il a fonctionné.

## Contexte (niveau 1, en une phrase)

Un **client applicatif** demande, pour une station Vélo'v, le nombre de vélos disponibles dans une heure.
Le système apprend sur les données ouvertes de la Métropole de Lyon (GBFS) et la météo (Open-Meteo).
Le **binôme d'exploitation** surveille le service, livre les modèles et réagit aux alertes.

## Conteneurs

```mermaid
flowchart LR
    client(["Client applicatif<br/>clé X-API-Key"])
    ops(["Binôme d'exploitation<br/>navigateur, terminal"])
    gbfs[["GBFS Métropole de Lyon<br/>+ Open-Meteo"]]

    subgraph vm["VM de l'école : docker compose"]
        proxy["Proxy Nginx<br/>TLS 443, 80 redirigé<br/>limite de débit"]
        api["API FastAPI<br/>/v1/predict, /ready, /metrics<br/>modèle dans l'image"]
        db[("PostgreSQL<br/>journal des prédictions<br/>base mlflow")]
        mlflow["MLflow<br/>runs, registre, alias champion"]
        prom["Prometheus<br/>scrape /metrics, alertes SLO"]
        graf["Grafana<br/>tableau de bord"]
        pipe["Pipeline de données<br/>velov.ingest, dbt, Prefect<br/>bronze, silver, gold DuckDB"]
        mon["velov.monitor<br/>dérive et MAE réelle<br/>rôle lecture seule"]
    end

    subgraph aws["AWS eu-north-1 (TP7, TP8, démonté le 10/12)"]
        ecr["ECR<br/>images velov-api"]
        task["Tâche Fargate<br/>même image d'API"]
        s3[("S3<br/>modèle champion<br/>versionné, TLS exigé")]
        sm["Secrets Manager<br/>clé d'API"]
        cw["CloudWatch Logs"]
    end

    client -- "HTTPS + X-API-Key" --> proxy
    client -.->|"HTTP + X-API-Key<br/>IP autorisées en /32"| task
    ops -- "HTTPS /grafana/, /prometheus/" --> proxy
    proxy --> api
    proxy --> graf
    proxy --> prom
    api -- "INSERT predictions" --> db
    prom -- "GET /metrics, 15 s" --> api
    graf --> prom
    mon -- "SELECT, lecture seule" --> db
    gbfs -- "HTTPS, toutes les 5 min" --> pipe
    pipe -- "table gold" --> mlflow
    mlflow --> db
    mlflow -- "export du champion<br/>(release.sh)" --> api
    ecr -- "image" --> task
    s3 -- "MODEL_URI au démarrage" --> task
    sm -- "API_KEY au démarrage<br/>(rôle d'exécution)" --> task
    task --> cw
```

| Conteneur | Technologie | Rôle | Exposition |
|---|---|---|---|
| Proxy | Nginx 1.30 | Seul point d'entrée de la VM : TLS, en-têtes de sécurité, limite de débit, `/metrics` en 404 | 80 (redirection), 443 |
| API | FastAPI, scikit-learn (ou ONNX) | Prédiction H+1, contrat strict, clé d'API sur `/v1/predict*` | `127.0.0.1:8000`, joignable par le proxy |
| PostgreSQL | PostgreSQL 17 | Journal des prédictions (vérité terrain à H+1), base de MLflow | `127.0.0.1:5432` |
| MLflow | MLflow 3.16 | Suivi des entraînements, registre, alias `champion` | `127.0.0.1:5000` |
| Prometheus | Prometheus 3 | Métriques de l'API, SLI de latence, alertes (runbook, section 7) | `127.0.0.1:9090`, `/prometheus/` authentifié |
| Grafana | Grafana 13 | Tableau de bord provisionné (débit, 5xx, SLI, modèle servi) | `127.0.0.1:3000`, `/grafana/` |
| Pipeline | Python, dbt, DuckDB, Prefect | Collecte bronze, silver et gold sous contrat, données d'entraînement | aucune (batch) |
| velov.monitor | Python, Evidently | Dérive et erreur réelle par station (runbook, section 8) | aucune (batch) |
| Tâche Fargate | ECS Fargate, 0,5 vCPU / 1 Go | Même image que la VM, modèle lu sur S3, clé injectée par Secrets Manager | IP publique, port 8000, IP autorisées seulement |

Décisions associées : [ADR 0003](adr/0003-deploiement-cloud.md) (Fargate), [ADR 0004](adr/0004-securite.md)
(clé d'API, secrets), [ADR 0002](adr/0002-livraison-du-modele.md) (livraison du modèle). Exploitation :
[runbook](runbook.md). Modèle : [model card](model_card.md).
