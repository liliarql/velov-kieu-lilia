# Model card : velov-availability

> Mise à jour le 10/12/2026 par le binôme b11. Chaque chiffre vient de `metadata.json` (écrit à
> l'entraînement), de `GET /v1/model` ou d'une mesure citée avec sa date.
> Inspirée de Mitchell et al., "Model Cards for Model Reporting" (2019).

## 1. Identité
- **Nom / version** : `velov-availability` 0.1.0. Deux artefacts portent cette version : il faut les
  distinguer par leur empreinte SHA-256 (affichée par `GET /v1/model`).

  | Où | Artefact | Entraîné le | Graine | Empreinte (début) | Registre |
  |---|---|---|---|---|---|
  | **Champion servi** : AWS Fargate (TP7, TP8) et VM depuis le 10/12/2026 | `export/champion/` (S3 `models/v3` sur Fargate, `models/` sur la VM) | 16/11/2026 | 7 | `baaa6708` | MLflow version 3, alias `champion`, run `e4d91b73` |
  | Ancien modèle de la VM (17/11 au 10/12, mesures TP5 et TP6) et poste local | `models/model.joblib` | 17/11/2026 (VM), 06/12/2026 (poste, même empreinte) | 42 | `3af98dc6` | aucun : modèle entraîné localement |

  Deux registres MLflow portent le champion depuis le 10/12/2026 :

  | Registre | Version | Alias | Run | Remarque |
  |---|---|---|---|---|
  | Poste (`mlflow.db`) | 3 | `champion` (et `previous-champion`) | `e4d91b73` | origine ; `challenger` = v5, non promu |
  | VM (serveur MLflow, `127.0.0.1:5000`) | 1 | `champion` | `1f66e3b2` | copie à l'identique de la v3 (`scripts/copier_version_registre.py`), tags `copie_de_version = 3` et `copie_de_run` |

  Vérifié le 10/12 : `velov.export --alias champion` depuis le registre de la VM rend le même artefact
  (empreinte `baaa6708`). `release.sh` peut donc de nouveau livrer le champion depuis la VM. L'API de la
  VM sert ce champion depuis 15:40 UTC (image `velov-api:m3-9763342`, `GET /v1/model` avec le registre,
  EX-13) ; l'ancien modèle est sauvegardé sur la VM dans `models.bak-20261210-1540/`.

  L'entraînement est déterministe : même graine et mêmes données donnent la même empreinte
  (`tests/test_model_quality.py::test_same_seed_same_artifact`). Le bucket S3 a été supprimé au
  teardown du 10/12/2026 ; le champion reste dans le registre MLflow local du binôme.
- **Responsables (binôme)** : b11, Kieu Minh Dung et Lilia Quispe.
- **Emplacement de l'artefact** : `model.joblib` + `metadata.json` (empreinte vérifiée avant chargement,
  sinon `/ready` répond 503). Image `velov-api` (le dossier `models/` y est copié) ; sur Fargate, le
  dossier est téléchargé depuis `MODEL_URI` au démarrage.

## 2. Usage prévu
- **Ce que le modèle prédit** : le nombre de vélos disponibles dans une station Vélo'v **une heure après**
  l'observation envoyée (`bikes_next_hour`), arrondi à 2 décimales et borné entre 0 et la capacité.
- **Utilisateurs et décisions alimentées** : un client applicatif connu (clé d'API, ADR 0004) qui envoie
  l'observation courante d'une station et affiche ou exploite la disponibilité prévue. Le modèle informe ;
  il ne décide rien seul.
- **Usages hors périmètre** :
  - garantir qu'un vélo sera disponible (c'est une estimation, avec une erreur moyenne d'environ 1,3 vélo) ;
  - prédire à un autre horizon qu'1 h, ou pour un autre réseau sans réentraînement ;
  - toute décision concernant une personne (le modèle ne voit aucune donnée d'abonné, section 9).

## 3. Données
- **Source, période couverte, volume** : historique `data/velov_history.csv` produit par le simulateur
  `velov.data` (graine fixe), au même schéma que le flux GBFS de la Métropole collecté en S3. Période du
  31/05/2026 22:00 au 29/08/2026 21:00 UTC, 20 stations, 43 180 lignes station × heure
  (36 460 en entraînement, 6 720 en test). Empreinte des données : `4a861c99…` (identique pour les deux artefacts).
- **Découpage entraînement / test** : **temporel**, les 14 derniers jours en test. On prédit le futur : un
  découpage aléatoire mettrait des heures postérieures dans l'entraînement et surestimerait la qualité
  (fuite d'information, EX-11).
- **Limites connues** : données simulées, pas encore le réseau réel ; une seule saison (été) ; pas
  d'événements exceptionnels (grèves, travaux, manifestations) ; météo réduite à la température et à la pluie.

## 4. Performance
| Métrique (fenêtre de test, 14 jours) | Modèle | Baseline (persistance) | Seuil d'acceptation |
|---|---|---|---|
| MAE (vélos), **champion v3** `baaa6708` (servi sur Fargate et sur la VM) | 1,345 | 1,879 | battre la persistance (ratio 0,72) |
| MAE (vélos), ancien modèle `3af98dc6` (VM jusqu'au 10/12) | 1,339 | 1,879 | battre la persistance (ratio 0,71) |
| MAE heures de pointe | 1,427 (champion) ; 1,415 (ancien) | | |

- Fenêtre de test : les 14 derniers jours de `data/velov_history.csv` (6 720 lignes), découpage temporel.
- Performance par segment : par station, voir section 8 (le seul endroit où un segment qui décroche se voit).

## 5. Contrat d'entrée / sortie
- **Champs d'entrée** (`src/velov/api/schemas.py`, champ inconnu refusé) : `station_id` entier ≥ 1 ;
  `timestamp` avec fuseau obligatoire (ISO 8601), normalisé en UTC ; `capacity` entier de 1 à 100 ;
  `bikes_available` entier ≥ 0 et ≤ `capacity` ; `temperature` en °C de −30 à 50 ; `is_raining` booléen.
  Lot : 1 à 1 000 observations. Toute violation donne 422, jamais 500 (EX-01).
- **Sortie** : `predicted_bikes` en vélos (réel ≥ 0, borné à la capacité), `target_timestamp` = t + 1 h en UTC,
  `model_version` et `station_id` (EX-03).
- **Entrée inconnue** : une nouvelle station est prédite sans erreur (`OneHotEncoder(handle_unknown="ignore")`),
  mais sans l'effet propre à la station : qualité plus faible, à surveiller par station (section 8).
- **Accès** : `POST /v1/predict*` exige l'en-tête `X-API-Key` (TP8) ; 401 sinon.

## 6. Risques et limites
- **Dérive attendue** : saisonnalité (le modèle n'a vu que l'été), froid hors domaine (le modèle extrapole),
  changement d'usage d'un quartier (« déménagement » : stations de bureaux qui deviennent résidentielles),
  travaux et nouvelles stations. Les trois scénarios ont été rejoués et mesurés en section 8.
- **Données personnelles** : non. Le modèle et l'API ne traitent que des observations par station ;
  justification et conditions d'évolution en section 9.

## 7. Exploitation
- Latence cible : 95 % des `/v1/predict` sous 200 ms (EX-16), suivi en continu par Prometheus (runbook, section 7).
- Fréquence de réentraînement prévue : sur alerte de `velov.monitor` (runbook, section 8), jamais
  automatiquement ; décision par la règle de promotion de S4.
- Lien vers le runbook : [docs/runbook.md](runbook.md) (alertes : section 7 ; dérive : section 8 ;
  clé d'API divulguée : section 10).

## 8. Monitoring (EX-21)
- **Outil** : `python -m velov.monitor`, sur les prédictions journalisées (table `predictions`), rôle en
  lecture seule `velov_ro`.
- **Référence** : la première semaine de la fenêtre de test du modèle servi (3 360 lignes, du 2026-08-15 au
  2026-08-22), avec les prédictions du modèle sur ces lignes. Ni l'entraînement (le modèle y paraît meilleur),
  ni les 14 jours (ils contiendraient la semaine surveillée).
- **Courant** : les 7 derniers jours journalisés, une ligne par station et par heure (la dernière prédiction
  si une heure a été rejouée), pour la version servie.
- **Colonnes surveillées** : `temperature`, `bikes_available`, `occupancy_rate`, `is_raining` (entrées),
  `predicted_bikes` (sortie). Score Evidently 0.7.23 : distance de Wasserstein normée (seuil 0,1) pour les
  numériques, Jensen-Shannon pour `is_raining`.
- **Erreur réelle** : MAE à H+1 face à la persistance, sur les mêmes lignes, globale et par station.
- **Seuils d'alerte** (code de sortie 1) : ratio global > 0,9 ; ou une station avec un ratio > 1,0 sur au
  moins 50 paires. Une dérive seule n'alerte pas.
- **Fréquence** : chaque semaine (crontab de la VM à mettre en place, Stretch du TP6).

### Semaines rejouées (2026-11-20, en local, VM injoignable)
Rejeu de la seconde semaine de test, décalée pour finir le 2026-11-14, à travers le proxy HTTPS ;
3 360 prédictions par semaine, 3 340 jugées (la dernière heure n'a pas encore sa vérité). Modèle 0.1.0.

| Semaine | Dérive (score) | MAE modèle | MAE persistance | Ratio | Pire station (ratio) | Alerte |
|---|---|---|---|---|---|---|
| Référence (sans rejeu) | — | — | — | 0,71 | 18 (0,90) | non |
| Normale | `temperature` 0,39 | 1,309 | 1,821 | 0,72 | 6 (0,99) | non |
| Froid, −15 °C | `temperature` 4,46 | 1,419 | 1,821 | 0,78 | 6 (0,97) | non |
| Déménagement | `temperature` 0,39, `bikes_available` 0,25, `occupancy_rate` 0,30, `predicted_bikes` 0,26 | 1,584 | 1,818 | 0,87 | 8 (1,18) | **oui** : stations 2, 5, 8, 11, 14, 17, 20 |

**Quelles colonnes dérivent, et pourquoi ?**
- Normale : seule `temperature` dérive (0,39). Fin août, il fait un peu plus frais que la semaine de
  référence : c'est de la saisonnalité, et l'erreur ne bouge pas. Une dérive n'est pas une panne.
- Froid : `temperature` dérive très fort (4,46), hors de tout ce que le modèle a vu ; les prédictions bougent à
  peine (0,09, sous le seuil). Le modèle se sert peu de la température.
- Déménagement : la température reste celle de la semaine normale, mais `bikes_available`, `occupancy_rate`
  et `predicted_bikes` dérivent : les 7 stations de bureaux se remplissent comme des stations résidentielles.

**Le ratio à la persistance, comparé à l'entraînement.** 0,71 à l'entraînement et sur la référence ;
0,72 en semaine normale (même niveau), 0,78 au froid (le modèle extrapole et perd 8 %), 0,87 au déménagement.
Les trois restent sous 0,9 : **le seuil global seul n'aurait rien vu**, même pendant le déménagement.

**Les stations les plus mal prédites : un segment qui décroche ?** Oui, au déménagement : les 7 stations
de bureaux, et elles seules, passent au-dessus de la persistance (ratio de 1,01 à 1,18 ; station 8 : MAE 1,34
contre 1,14). Le modèle y fait pire que de ne rien prédire, alors que la moyenne cache le problème.
Au froid et en semaine normale, aucune station ne dépasse 1,0.

**Réentraîner ou non, et le seuil retenu.**
- Normale et froid : non. L'erreur reste dans la marge ; la dérive de la température est notée ici.
- Déménagement : oui, après analyse : le comportement des stations 2, 5, 8... a changé durablement (dérive du
  concept), le modèle doit l'apprendre. `velov.retrain`, puis la règle de promotion de S4 et une décision humaine.
- Seuils retenus : **0,9 en global** et **1,0 par station** (au moins 50 paires). Sur les deux seules semaines
  hors entraînement dont on dispose (référence et semaine normale), aucun des deux n'aurait sonné : zéro
  fausse alerte. Le déménagement est détecté par le seuil par station, pas par le global.
- **Limite connue** : la marge du seuil par station est mince (0,99 pour la station 6 en semaine normale).
  Deux semaines d'historique hors entraînement ne suffisent pas à calibrer : à recaler par backtest sur
  plusieurs semaines quand la collecte en aura accumulé, avec le nombre de fausses alertes qu'il aurait données.

## 9. Limites et données — revue TP8

Mise à jour : 10/12/2026, binôme B11. Cette section complète les rubriques précédentes sans
inventer de métriques ni confondre le modèle local avec le champion servi sur AWS.

### Périmètre actuel

Le pipeline et l’API utilisent des observations au niveau station : identifiant de station,
horodatage, capacité, vélos disponibles, température et pluie. Ils ne traitent aucune donnée
personnelle d’abonné : ni nom, identifiant d’abonné, paiement, ni trajectoire individuelle.
Le numéro de station désigne une infrastructure, pas une personne. La prédiction est un nombre
de vélos disponibles à H+1, non une prédiction du comportement d’un abonné.

Cette absence de données d’abonné ne s’étend pas à tous les logs d’infrastructure : les logs
du proxy peuvent contenir des IP de clients. Leur accès et leur conservation doivent être
maîtrisés ; les clés d’API ne doivent jamais être journalisées ou intégrées aux jeux de données.

### Limites du modèle et du service

Les événements exceptionnels, la saisonnalité et les nouvelles stations peuvent dégrader les
prédictions. Le résultat n’est pas une garantie de disponibilité et ne convient pas à une
décision concernant une personne. Une clé d’API protège l’accès métier, pas contre une dérive
ou un biais du modèle ; elle ne remplace ni la validation des entrées ni le suivi des performances.
Les mesures locales ne prouvent pas les performances du champion déployé.

### Si des trajets d’abonnés entraient dans le pipeline

Les origines, destinations et horaires reliés à un abonné pourraient révéler des habitudes
et permettre une réidentification, même sans nom. Ne pas les intégrer au pipeline actuel
sans revue préalable avec le responsable des données et, selon l’organisation, le DPO.

Il faudrait définir la finalité et la base légale, minimiser les champs et la granularité,
privilégier des agrégats station/heure, fixer les durées de conservation et les modalités de
suppression, limiter et tracer les accès, et réévaluer les risques de réidentification ainsi
que les performances par segment. La pseudonymisation ne suffit pas à affirmer l’anonymat.
La nécessité d’une analyse d’impact et les obligations d’information seraient à examiner avant
collecte. Mettre à jour cette model card et l’[ADR sécurité](adr/0004-securite.md) avant déploiement.
