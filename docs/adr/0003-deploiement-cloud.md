# ADR-0003 : Déployer l'API sur AWS Fargate (service ECS à une tâche)

- Statut : proposé (à valider en binôme)
- Date : 08/12/2026
- Auteurs : binôme b11

## Contexte

L'API de prédiction (FastAPI, scikit-learn) tourne sur la VM de l'école depuis S2. Le TP7 la
déploie sur AWS, avec les contraintes suivantes :

- **Même image que sur la VM** : contrat d'API de S2, `/ready` utilisé comme healthcheck,
  `/metrics` Prometheus de S6.
- **SLO de S5** : p95 ≤ 200 ms sur `POST /v1/predict`, moins de 1 % d'erreurs.
- **Modèle lu depuis S3** (`MODEL_URI`), sans dépendre de la VM.
- **Budget** : alerte à 100 $/mois. Région imposée `eu-north-1`. Le binôme découvre AWS.
- **Usage** : l'application envoie l'observation courante (vélos disponibles, météo) et attend
  une réponse immédiate. Le trafic réel n'est pas connu : les niveaux de `docs/couts.md` sont des
  hypothèses.

## Options envisagées

Coûts mensuels calculés avec la liste de prix publique AWS `eu-north-1` (25/11/2026), à la
demande, hors offre gratuite (détail dans `docs/couts.md`).

| Option | Avantages | Inconvénients |
|---|---|---|
| A. **Fargate**, service ECS à 1 tâche (0,5 vCPU / 1 Go) | Image de la VM inchangée. Processus permanent : pas de démarrage à froid, `/metrics` et connexion PostgreSQL conservés. Mesuré : p95 72 ms à 25 usagers, réseau compris, 0 % d'erreurs | Coût fixe de **≈ 23,5 $/mois** même sans trafic (tâche + IPv4). Plusieurs tâches demandent un ALB (≈ 25 $/mois de plus) |
| B. **Lambda** (image conteneur, URL de fonction) | Paie à la requête : 0,20 $ par million + 0,0000166667 $ par Go-seconde. Avec l'hypothèse 1 Go et 20 ms facturées par appel : ≈ 0,7 $ (faible), ≈ 7 $ (nominal), ≈ 70 $ (pic). Rien à payer sans trafic | Démarrage à froid **non mesuré** : import de pandas et scikit-learn, puis téléchargement du modèle depuis S3. Risque direct sur le p95 de 200 ms. Il faut un adaptateur Lambda (code et image modifiés). `/metrics` en mode scrape inutilisable : il n'y a pas de processus permanent |
| C. **Batch horaire** (tâche Fargate lancée par EventBridge Scheduler, prédictions écrites sur S3) | Le moins cher : avec l'hypothèse de 2 min par exécution, ≈ 0,8 $/mois (24,3 h de tâche + IPv4) | Ne répond pas à la question posée : l'API prend l'observation **du moment** envoyée par l'application. Un batch précalcule à partir de données qu'il devrait collecter lui-même (GBFS) et sert des prédictions qui ont jusqu'à une heure de retard |

## Décision

Nous retenons **A, Fargate**, parce que c'est la seule option qui :

- respecte le SLO **mesuré** (p95 72 ms à 25 usagers depuis le poste, réseau compris) ;
- reprend l'image et le contrat d'API sans modification ;
- garde l'observabilité de S6.

Le surcoût par rapport à Lambda est réel au trafic faible et nominal (≈ 23 $ contre 1 à 7 $ par
mois). Nous l'acceptons tant que le démarrage à froid de Lambda n'est pas mesuré, et tant que le
TP8 doit sécuriser ce même déploiement.

Lambda est écartée faute de preuve sur le SLO, pas pour son prix. Le batch est écarté parce qu'il
change le produit : il ne prédit pas à partir de l'observation envoyée.

## Conséquences

- **Plus facile** : une seule image pour la VM et le cloud. Rollback = changer `image_tag` ou
  `model_version` dans Terraform. `/ready` sert de healthcheck ECS.
- **À surveiller** : le coût est piloté par les **heures allumées**, pas par le trafic. Mettre le
  service à `desired_count = 0` hors usage. L'IPv4 publique est payée tant qu'une tâche tourne.
- **Non mesuré** : la capacité maximale d'une tâche à 0,5 vCPU (non saturée à 23 req/s). Le pic à
  3 tâches est une borne prudente.
- **Ce qui ferait changer la décision** :
  - si le trafic moyen reste sous ≈ 17 req/s, seuil où Lambda (0,53 $ par million de requêtes
    sous nos hypothèses) égale le coût fixe d'une tâche, **et** qu'un démarrage à froid mesuré
    tient le SLO (ou qu'on accepte la concurrence provisionnée), alors Lambda ;
  - si l'application peut afficher des prédictions précalculées à l'heure, alors le batch horaire ;
  - si le pic dépasse durablement une tâche, alors ALB et autoscaling (Stretch du TP7), avec
    environ 25 $/mois de coût fixe en plus.
