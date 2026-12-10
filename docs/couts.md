# Coûts du déploiement cloud (TP7, EX-22)

Binôme : `b11` · Région : `eu-north-1` (Stockholm, imposée par le compte) · Date de la mesure : `08/12/2026`

## 1. Mesure

Commande lancée depuis le poste, **en télétravail** (pas depuis la salle : voir la note réseau),
vers la tâche Fargate (image `velov-api-b11:2604804`, modèle `s3://velov-models-b11/models/v3`) :

```bash
locust -f loadtest/locustfile.py --headless -u 10 -r 2 -t 2m --host http://$IP:8000 --csv results/cloud-fargate-v3/u10
# même commande à 25 usagers, pour comparer au palier de S5 :
locust -f loadtest/locustfile.py --headless -u 25 -r 5 -t 2m --host http://$IP:8000 --csv results/cloud-fargate-v3/u25
```

Modèle servi : champion `velov-availability` **v3** (alias `champion`, run `e4d91b73`) du registre
MLflow **local du TP4**, exporté avec `python -m velov.export --alias champion` le 08/12/2026
(empreinte SHA-256 vérifiée). La VM n'était pas joignable en télétravail : à comparer en cours
avec le champion du registre de la VM, et à remplacer s'il diffère.

Chiffres de `POST /v1/predict` (Locust, 2 minutes par palier) :

| | VM (S5, 1 worker / 1 CPU) | Fargate 10 usagers | Fargate 25 usagers |
|---|---|---|---|
| p50 (ms) | non reporté | 57 | 58 |
| p95 (ms) | 100 (25 usagers) | 71 | 77 |
| p99 (ms) | non reporté | 110 | 120 |
| Débit total (req/s) | 21,7 (25 usagers) | 9,3 | 23,0 |
| Erreurs (%) | 0 | 0 (0 / 1 106) | 0 (0 / 2 733) |

Source VM : `docs/runbook.md`, section 3 (campagne du 17/11/2026, palier 25 usagers). Une première
série avec le modèle provisoire `models/v0` (`results/cloud-fargate-v0/`) avait donné des chiffres équivalents (p95 70 et 72 ms).

**La latence cloud inclut le trajet réseau poste → Stockholm.** Dix `GET /health` avec `curl`
donnent une médiane de 100 ms (min 94, max 123). Chaque appel `curl` ouvre une connexion TCP, soit
environ deux allers-retours : un aller-retour vaut donc environ 50 ms (estimation). Locust réutilise
ses connexions : sur les 57 ms de p50, la plus grande partie est du réseau, et le temps de
traitement dans la tâche est de l'ordre de 5 à 10 ms (déduit, pas mesuré dans la tâche).

À 25 usagers, la tâche Fargate (0,5 vCPU) reste nettement sous le SLO (p95 ≤ 200 ms) : la capacité
maximale d'une tâche n'est pas atteinte et **n'a pas été mesurée**. À refaire depuis la salle
avec les paliers de S5 (`loadtest/paliers.sh`) pour une comparaison à réseau égal.

## 2. Hypothèses

Prix : liste de prix publique AWS pour `eu-north-1`, publication du 25/11/2026, à la demande,
hors offre gratuite et hors taxes.

| Hypothèse | Valeur | Source |
|---|---|---|
| Tâche Fargate | 0,5 vCPU / 1 Go, x86, 1 tâche | `deploy/ecs/taskdef.json` |
| Prix Fargate | 0,0445 $ par vCPU-heure, 0,0049 $ par Go-heure, soit **0,02715 $/h** par tâche | liste de prix AmazonECS |
| Heures allumées par mois | 730 h (service 24 h/24, une tâche minimum en permanence) | hypothèse |
| Requêtes par mois | 0,5 / 5 / 50 req/s en moyenne, soit 1,3 / 13,1 / 131 millions | hypothèse (voir tableau 3) |
| Requêtes tenues par une tâche | au moins 23 req/s sous SLO (mesuré, non saturé) | mesure ci-dessus |
| IPv4 publique | 0,005 $/h, soit 3,65 $ par mois et par adresse | liste de prix AmazonVPC |
| Stockage ECR | 0,10 $ par Go-mois ; image de 0,195 Go, soit 0,02 $/mois | liste de prix AmazonECR, `describe-images` |
| Stockage S3 | 0,023 $ par Go-mois ; modèle de 0,7 Mo et state Terraform : moins de 0,01 $/mois | liste de prix AmazonS3 |
| Journaux | 0,54 $ par Go ingéré ; 93 octets par requête (67 mesurés + 26 de surcoût CloudWatch), soit 0,05 $ par million de requêtes ; rétention 7 jours, stockage négligeable | liste de prix AmazonCloudWatch, `filter-log-events` sur 500 lignes |
| Pic : répartiteur de charge | ALB 0,02394 $/h (17,48 $/mois) + 1 à 2 LCU à 0,0076 $/h (5,55 à 11,10 $/mois) + 2 IPv4 (7,30 $/mois) | liste de prix AWSELB ; nombre de LCU = hypothèse |

## 3. Estimation (AWS Pricing Calculator)

Lien public de l'estimation : https://calculator.aws/#/estimate?id=a4319223ecb429f348b56d45b05c14221a9213a2
(le recopier ne suffit pas, le total est repris ci-dessous : le lien peut expirer)

Estimation saisie le 08/12/2026 pour le **niveau nominal**, région Europe (Stockholm) :
**24,15 $/mois**. Détail : AWS Fargate 19,82 $ (1 tâche, 730 h, 0,5 vCPU, 1 Go, x86, Linux) ;
Amazon VPC 3,65 $ (1 IPv4 publique) ; Amazon ECR 0,02 $ (0,2 Go) ; Amazon CloudWatch 0,66 $
(1,22 Go de journaux ingérés). Ce total est identique au calcul fait à partir de la liste de prix
(section 2). Les niveaux faible et pic ont été calculés avec les mêmes prix unitaires, sans
estimation séparée dans le calculateur.

| Niveau de trafic | Requêtes / mois | Configuration | Coût mensuel |
|---|---|---|---|
| Faible (0,5 req/s) | 1,3 M | 1 tâche, 1 IPv4 | ≈ 23,6 $ (Fargate 19,82 + IPv4 3,65 + journaux 0,07 + ECR 0,02) |
| Nominal (5 req/s) | 13,1 M | 1 tâche, 1 IPv4 | ≈ 24,2 $ (Fargate 19,82 + IPv4 3,65 + journaux 0,66 + ECR 0,02) |
| Pic (50 req/s) | 131 M | 3 tâches derrière un ALB (50 / 23 arrondi au-dessus), 3 + 2 IPv4 | ≈ 107 à 113 $ (Fargate 59,46 + IPv4 tâches 10,95 + ALB 17,48 + IPv4 ALB 7,30 + LCU 5,55 à 11,10 + journaux 6,60 + ECR 0,02) |

Postes fixes, payés même sans trafic : la tâche elle-même (19,82 $/mois tant qu'elle tourne),
son IPv4 publique (3,65 $/mois), le stockage ECR (0,02 $) et S3 (moins de 0,01 $). Au pic,
l'ALB et ses deux IPv4 (24,78 $/mois) s'ajoutent, même la nuit.

## 4. Ce qu'on en conclut

Coût pour 1 000 prédictions au niveau nominal : **≈ 0,0018 $** (24,2 $ / 13 140 milliers de requêtes).

- Le coût dépend des **heures allumées**, presque pas du trafic : passer de 0,5 à 5 req/s
  ne coûte que 0,6 $ de plus par mois. À faible trafic, on paie surtout une tâche qui attend.
- Le premier poste à surveiller est donc le temps allumé : en TP, le service est remis à
  0 tâche en fin de séance (`desired_count = 0`), ce qui supprime Fargate et l'IPv4.
- Le pic n'a pas été mesuré au-delà de 25 usagers : le nombre de tâches (3) est une borne
  prudente, à confirmer par un test de saturation d'une tâche.

Décision et alternatives : voir `docs/adr/0003-deploiement-cloud.md`.
