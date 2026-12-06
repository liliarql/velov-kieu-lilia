# Extension : Autre réseau GBFS · niveau 3

> Proposition à comparer avec `docs/extension.md` (Monitoring ML planifié). Le fichier de l'extension
> retenue deviendra `docs/extension.md`. Les objectifs chiffrés sont écrits **avant** la mesure.
>
> Périmètre obligatoire (guide S6, d'après la slide) : **collecte lancée avant le 27/11, pipeline
> paramétré, comparaison à la persistance.**
>
> ⚠️ **Bloquant à lever avec l'intervenant avant tout choix.** Au 06/12, aucune collecte n'a été lancée,
> la date du 27/11 est donc dépassée. Sans son accord sur un démarrage tardif, cette extension ne
> respecte pas son périmètre.

## La question

Le pipeline Vélo'v (ingestion, dbt, contrat, entraînement) est-il vraiment réutilisable ? Peut-on
l'appliquer tel quel, par simple paramètre, à un autre réseau de vélos en libre-service ? Et le modèle
entraîné sur ce réseau bat-il la persistance (« dans 1 h, il y aura autant de vélos que maintenant ») ?

Ce que l'extension garantit :

1. le même code sert Lyon et un second réseau, en changeant seulement une configuration, et les tests
   Lyon passent toujours (non-régression) ;
2. une collecte réelle et continue dont la complétude est mesurée ;
3. une mesure honnête du modèle face à la persistance sur des données que personne n'a simulées.

**Réseau proposé : Naolib (Nantes)**, opéré par JCDecaux comme Vélo'v. Flux vérifié le 06/12 :
`https://api.cyclocity.fr/contracts/nantes/gbfs/v3/gbfs.json`, source : liste officielle MobilityData
`systems.csv`.

- 120 stations, capacité maximale 70 : compatible avec le contrat actuel (≤ 80).
- Alternatives vérifiées : Amiens (Velam, 45 stations, plus petit) et Toulouse (VélÔToulouse,
  466 stations, plus lourd).

Ce que le flux révèle déjà : **ce n'est pas un simple changement d'URL.** Le flux Lyon utilisé par
`ingest.py` est en GBFS 2.3. Celui de Nantes est en **GBFS 3.0**, et le format change :

| Élément | Lyon (2.3, actuel) | Nantes (3.0) | Impact |
|---|---|---|---|
| Vélos disponibles | `num_bikes_available` | `num_vehicles_available` | staging dbt |
| `last_updated` | entier (epoch) | texte ISO 8601 | staging dbt, idempotence de l'ingestion |
| Météo Open-Meteo | coordonnées de Lyon en dur | coordonnées de Nantes | `ingest.py` |

Le paramétrage est donc un vrai travail : c'est ce qui rend l'extension intéressante.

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

**Volume attendu** : avec un démarrage début décembre, environ 3 à 4 semaines de données. C'est assez
pour une semaine de test, mais court pour un modèle horaire. Cette limite sera écrite dans la model card.

## Où ça tourne

**La collecte, c'est la contrainte n° 1** : un flux GBFS n'a pas d'historique, et chaque instantané
manqué est perdu. L'ADR (`docs/adr/0004-collecte-gbfs.md`) choisira parmi :

- **la crontab de la VM**, si la VM tourne en continu même quand on ne peut pas s'y connecter. C'est à
  vérifier en S7 : c'est la question qui décide de tout.
- **un workflow GitHub Actions planifié** : toujours allumé, mais l'exécution peut être retardée ou
  sautée aux heures chargées. Les données ne doivent pas aller dans le dépôt principal (le
  `.gitignore` exclut `data/`), il faut donc un dépôt ou une branche dédiée, ou des artefacts.
- **un poste personnel** : écarté, il s'éteint la nuit.

**En local** : le paramétrage (configuration par réseau), le staging dbt compatible GBFS 3.0, les
fixtures Nantes pour les tests, l'entraînement et l'évaluation sur les données collectées.

**Sur la VM, en S7 (08/12) ou S8 (10/12)** : démarrage ou vérification de la collecte, puis mesure finale
sur la VM.

## Qui fait quoi

Proposition, à valider ensemble :

- **A (Lilia)** : configuration par réseau dans `ingest.py`, staging dbt compatible 2.3 et 3.0,
  fixtures Nantes, non-régression Lyon.
- **B (Kieu Minh Dung)** : mise en route et surveillance de la collecte (complétude, trous), ADR 0004,
  entraînement et évaluation face à la persistance, model card Nantes.
- **Ensemble** : runbook (que faire si la collecte s'arrête), mesures finales, relecture croisée.

## Si ça ne marche pas

Périmètre réduit livré quand même :

- le pipeline paramétré qui passe sur Lyon et sur des fixtures Nantes enregistrées ;
- l'évaluation face à la persistance sur ce qui a été collecté, même court, avec la limite écrite.

Si la collecte n'a pas pu démarrer à temps, il n'y a pas de données à mesurer, et donc pas d'extension
complète : « une ★★★ à moitié ne vaut pas plus qu'une ★ complète ». C'est pour cela que le bloquant du
haut se règle avec l'intervenant **avant** de choisir cette extension.
