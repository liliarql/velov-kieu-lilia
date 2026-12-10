# Extension : Autre réseau GBFS · niveau 3

> Extension retenue par le binôme (10/12/2026). L'autre proposition, non retenue, est conservée dans
> `docs/extension-monitoring-ml.md`. Les objectifs chiffrés sont écrits **avant** la mesure.
>
> Périmètre obligatoire (guide S6, d'après la slide) : **collecte lancée avant le 27/11, pipeline
> paramétré, comparaison à la persistance.**
>
> **Démarrage tardif de la collecte.** Aucune collecte n'était lancée au 27/11. Le 10/12, l'intervenant
> a indiqué que la quantité de données n'est pas un critère : la collecte démarre donc dès que possible,
> et la durée réellement couverte sera écrite dans la model card.

## La question

Le pipeline Vélo'v (ingestion, dbt, contrat, entraînement) est-il vraiment réutilisable ? Peut-on
l'appliquer tel quel, par simple paramètre, à un autre réseau de vélos en libre-service ? Et le modèle
entraîné sur ce réseau bat-il la persistance (« dans 1 h, il y aura autant de vélos que maintenant ») ?

Ce que l'extension garantit :

1. le même code sert Lyon et un second réseau, en changeant seulement une configuration, et les tests
   Lyon passent toujours (non-régression) ;
2. une collecte réelle et continue dont la complétude est mesurée ;
3. une mesure honnête du modèle face à la persistance sur des données que personne n'a simulées.

**Réseau retenu : Naolib (Nantes)**, opéré par JCDecaux comme Vélo'v. Source : liste officielle
MobilityData `systems.csv`.

Le réseau publie deux versions du flux (vérifiées le 10/12) :

- **GBFS 2.3**, retenue : `https://api.cyclocity.fr/contracts/nantes/gbfs/gbfs.json` (sous-flux en
  `/v2/`) ;
- GBFS 3.0 : `https://api.cyclocity.fr/contracts/nantes/gbfs/v3/gbfs.json` (voir « Pour aller plus
  loin »).

Caractéristiques du flux 2.3 au 10/12 : 120 stations, capacité maximale 70, compatible avec le contrat
actuel (≤ 80). Alternatives vérifiées le 06/12 : Amiens (Velam, 45 stations, peu de signal) et
Toulouse (VélÔToulouse, 466 stations, aussi lourd que Lyon).

**Pourquoi la version 2.3** : c'est la version du flux Lyon lu par `ingest.py`, et les champs sont
identiques (comparaison du 10/12) :

| Fichier | Lyon (2.3, actuel) | Nantes (2.3) |
|---|---|---|
| `station_status` | `station_id`, `num_bikes_available`, `num_docks_available`, `last_reported`, `is_installed`, `is_renting`, `is_returning`… | mêmes champs |
| `station_information` | `station_id`, `name`, `capacity`, `lat`, `lon`… | mêmes champs |

Ce qui change, d'après la lecture de `src/velov/ingest.py` :

| Élément | Aujourd'hui | Paramétrage à faire |
|---|---|---|
| Index GBFS | `GBFS_INDEX` en dur sur Lyon | URL fournie par la configuration du réseau |
| Météo Open-Meteo | coordonnées de Lyon en dur dans l'URL | coordonnées fournies par la configuration du réseau |
| Bronze | un seul dossier | un dossier par réseau, pour ne jamais mélanger Lyon et Nantes |

Le staging dbt, le contrat et l'entraînement devraient fonctionner sans changement puisque le format
est le même. C'est une hypothèse : elle sera vérifiée sur des fixtures Nantes enregistrées depuis le
vrai flux.

## La mesure

| Métrique | Référence | Objectif |
|---|---|---|
| MAE du modèle à H+1 sur Nantes, fenêtre de test d'une semaine | MAE de la persistance, mêmes lignes | ratio modèle / persistance < 1 |
| Même chose, par station et en heures de pointe | persistance | stations pires que la persistance listées et expliquées |
| Complétude de la collecte | 12 instantanés attendus par heure | taux mesuré, trous datés et expliqués |
| Non-régression Lyon | état actuel (tests et `dbt build` sur les fixtures) | identique |

**Protocole** :

- collecte toutes les 5 minutes, du démarrage jusqu'au gel des données (début janvier, avant le tag du
  10/01) ;
- découpage temporel : la dernière semaine sert de test, tout ce qui précède sert à l'entraînement ;
- même code, même graine, même modèle que pour Lyon : seule la configuration change ;
- comparaison au ratio de Lyon (0,71 sur le simulateur), en précisant que l'un vient de données réelles
  et l'autre de données simulées.

**Volume attendu** : avec un démarrage mi-décembre, environ 3 semaines de données. C'est assez pour une
semaine de test, mais court pour un modèle horaire (une seule période de fêtes, pas de saisonnalité).
L'intervenant n'en fait pas un critère ; la limite sera tout de même écrite dans la model card.

## Où ça tourne

**La collecte, c'est la contrainte n° 1** : un flux GBFS n'a pas d'historique, et chaque instantané
manqué est perdu. L'ADR (`docs/adr/0004-collecte-gbfs.md`) choisira parmi :

- **la crontab de la VM**, si la VM tourne en continu même quand on ne peut pas s'y connecter. Le
  10/12 (S8) est le dernier créneau en salle pour le vérifier.
- **un workflow GitHub Actions planifié** : toujours allumé, mais l'exécution peut être retardée ou
  sautée aux heures chargées. Les données ne doivent pas aller dans le dépôt principal (le
  `.gitignore` exclut `data/`), il faut donc un dépôt ou une branche dédiée, ou des artefacts.
- **un poste personnel** : écarté, il s'éteint la nuit.

**En local** : le paramétrage (configuration par réseau), les fixtures Nantes pour les tests,
l'entraînement et l'évaluation sur les données collectées.

**Sur la VM** : démarrage ou vérification de la collecte si c'est l'option retenue, puis mesure finale.

## Qui fait quoi

Proposition, à valider ensemble :

- **A (Lilia)** : configuration par réseau dans `ingest.py` (index GBFS, coordonnées météo, dossier
  bronze), fixtures Nantes, non-régression Lyon.
- **B (Kieu Minh Dung)** : mise en route et surveillance de la collecte (complétude, trous), ADR 0004,
  entraînement et évaluation face à la persistance, model card Nantes.
- **Ensemble** : runbook (que faire si la collecte s'arrête), mesures finales, relecture croisée.

## Pour aller plus loin (optionnel)

Accepter aussi le flux **GBFS 3.0** de Nantes, dont le format change :

| Élément | GBFS 2.3 | GBFS 3.0 | Impact |
|---|---|---|---|
| Vélos disponibles | `num_bikes_available` | `num_vehicles_available` | staging dbt |
| `last_updated` | entier (epoch) | texte ISO 8601 | staging dbt, idempotence de l'ingestion |

Ce n'est pas nécessaire pour la mesure. Cela montrerait que le pipeline résiste à un changement de
version du flux.

## Si ça ne marche pas

Périmètre réduit livré quand même :

- le pipeline paramétré qui passe sur Lyon et sur des fixtures Nantes enregistrées ;
- l'évaluation face à la persistance sur ce qui a été collecté, même court, avec la limite écrite.

Sans collecte, il n'y a rien à mesurer, et donc pas d'extension complète : « une ★★★ à moitié ne vaut
pas plus qu'une ★ complète ». La collecte démarre donc avant tout le reste.
