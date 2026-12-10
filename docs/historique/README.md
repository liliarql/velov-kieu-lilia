# Historique des TP1 à TP4

Le cours fait repartir chaque binôme de la référence commune `s4-end` avant S5
(« Récap TP1 à TP4 · Repartir sur la même base »). Le code de nos TP1 à TP4 a donc été remplacé
par cette référence, qui est celle de la branche TP8 : API, image Docker, pipeline dbt
(`velov_dbt/`), MLflow et CI.

Les branches de ces TP sont rattachées à l'historique de la branche TP8 (fusion « ours » : leur
historique est inclus, leur code n'écrase pas la référence). Elles restent consultables sur le fork :

| TP | Branches et tags | Contenu |
|---|---|---|
| TP1 | `tp1-lilia` | API FastAPI du modèle v0, Dockerfile, redirection de `/` vers `/docs` |
| TP2 | `tp2-minh-dung` | API conteneurisée, prédictions journalisées dans PostgreSQL |
| TP3 | `tp3-lilia`, `tp3-minh-dung`, tag `tp3` | Ingestion bronze, dbt silver et gold sous contrat, démo bronze, audit |
| TP4 | `tp4`, `tp4-lilia` | Suivi MLflow, registre, promotion, livraison et CI |

Documents propres à nos branches, absents de la référence, conservés tels quels dans `tp3/` :

| Fichier | Origine | Contenu |
|---|---|---|
| [0002-pipeline-micro-batch.md](tp3/0002-pipeline-micro-batch.md) | `tp3-minh-dung` | ADR du TP3 : pipeline en micro-batch |
| [0002-batch-micro-batch-streaming.md](tp3/0002-batch-micro-batch-streaming.md) | `tp3-lilia` | ADR du TP3 : batch, micro-batch ou streaming |
| [audit-s3.md](tp3/audit-s3.md) | `tp3-minh-dung` | Audit du pipeline (S3) |
| [validation-tp3.md](tp3/validation-tp3.md), [validation-tp3-results.txt](tp3/validation-tp3-results.txt) | `tp3-minh-dung` | Validation depuis un clone propre et résultats H+1 |
| [preparation-orale-tp3.md](tp3/preparation-orale-tp3.md) | `tp3-minh-dung` | Préparation de l'oral du TP3 |

Ces ADR portent le numéro 0002 de l'époque ; les ADR en vigueur sont dans `docs/adr/` (0001 à 0006).
Les fichiers bronze de démonstration du TP3 (`data/demo/`) ne sont pas recopiés : la référence fournit
`data/fixtures/`, régénérable avec `scripts/make_fixtures.py`.
