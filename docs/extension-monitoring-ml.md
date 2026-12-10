# Extension : Monitoring ML planifié · niveau 3

> **Proposition non retenue** (10/12/2026) : le binôme a choisi l'extension « Autre réseau GBFS »,
> décrite dans `docs/extension.md`. Cette fiche est conservée pour mémoire, sans changement.

## La question

En S6, `velov.monitor` alerte si le ratio MAE modèle / MAE persistance dépasse **0,9** au global, ou
**1,0** sur une station (au moins 50 paires). Ces seuils ont été posés à la main sur deux semaines hors
entraînement, et ils sont fragiles :

- la station 6 fait déjà **0,99** sur la semaine normale : à un cheveu d'une fausse alerte ;
- la semaine « déménagement » donne **0,87** au global : le seuil global ne la voit pas, seules les
  alertes par station la rattrapent ;
- le monitoring ne tourne que si quelqu'un le lance.

**Question** : quels seuils, global et par station, sonnent sur une vraie dégradation sans sonner sur
une semaine normale, et en combien de jours une dégradation est-elle détectée quand le monitoring
tourne seul, chaque jour ?

Ce que l'extension garantit :

1. des seuils justifiés par l'historique (« sur combien de semaines passées auraient-ils sonné ? ») ;
2. un monitoring qui s'exécute sans humain, dont l'absence d'exécution se voit et alerte ;
3. un scénario de dégradation conçu par nous, détecté dans un délai mesuré.

## La mesure

**Backtest walk-forward** sur l'historique (`data/velov_history.csv` : 90 jours, 20 stations,
2026-05-31 → 2026-08-29, seed fixe). Pour chaque semaine k à partir de la 5e : modèle entraîné sur
les semaines précédentes seulement, ratios global et par station mesurés sur la semaine k. Cela donne
environ 8 semaines hors échantillon × 20 stations : la distribution des ratios « normaux ».

| Métrique | Référence (avant) | Objectif (après) |
|---|---|---|
| Fausses alertes globales sur les semaines normales | seuils actuels 0,9 / 1,0 / 50 paires | 0 sur N semaines |
| Fausses alertes station (couples semaine × station) | seuils actuels | au plus 1 sur N × 20 |
| Scénarios détectés : froid, déménagement, scénario conçu | seuils actuels | 3 sur 3 |
| Délai de détection du scénario conçu (run quotidien, fenêtre de 7 jours) | seuils actuels | au plus 4 jours |

L'erreur reste toujours jugée **face à la persistance**, au global et par station. La dérive Evidently
reste un signal d'explication, pas d'alerte (S6).

**Scénario conçu : dérive progressive.** À partir du jour 1, trois stations voient leur disponibilité
glisser de 5 % de leur capacité par jour (un nouveau générateur de trafic à proximité). L'effet est
invisible au jour 1 et fort au jour 7. Contrairement au « froid » (brutal) et au « déménagement » (une
marche au jour 3), il mesure la **sensibilité** et le **délai**, ce que les seuils actuels ne disent pas.

**Protocole** :

- `python -m velov.backtest` (à écrire) produit `reports/backtest.json` et le tableau avant/après ;
- les seuils retenus et les options écartées vont dans un ADR (`docs/adr/0004-seuils-monitoring.md`) :
  un seuil unique, un seuil par station, ou un seuil relatif au ratio de référence de chaque station ;
- pour le délai : nouvelle option `--jusqua <instant>` de `velov.monitor`, qui rejoue « ce qu'aurait
  vu le run du jour d ». Une semaine de runs quotidiens se mesure ainsi en quelques minutes.

**Planification** : `velov.monitor` lancé chaque jour par la crontab de la VM, code de sortie
journalisé. Le ratio global, le nombre de stations en alerte et l'horodatage du dernier run sont exposés
à Prometheus (Pushgateway, à comparer dans l'ADR au textfile collector et à un déploiement Prefect
planifié). Deux règles sont prévues, testées avec `promtool` :

- ratio au-dessus du seuil calibré ;
- monitoring absent depuis plus de 26 h.

Un panneau Grafana est ajouté au tableau `velov-api`.

## Où ça tourne

**En local** : le backtest (CSV du simulateur, sans base), la calibration, le scénario conçu dans
`velov.replay`, l'option `--jusqua`, les tests unitaires, les règles `promtool` et la pile compose
complète avec Pushgateway.

**Sur la VM, en S7 (08/12) ou S8 (10/12)** : la crontab quotidienne réelle, la Pushgateway dans
`compose.monitoring.yaml`, le rejeu de la semaine normale puis du scénario conçu à travers le proxy
HTTPS, les alertes vues dans Prometheus et Grafana. S8 sert à la mesure finale.

## Qui fait quoi

Proposition, à valider ensemble :

- **A (Lilia)** : backtest walk-forward, calibration des seuils, ADR 0004, section Monitoring de la
  model card.
- **B (Kieu Minh Dung)** : scénario conçu dans `velov.replay`, option `--jusqua`, planification
  (crontab, Pushgateway, règles d'alerte et `promtool`, panneau Grafana), runbook §8.
- **Ensemble** : mesures sur la VM en S7 et S8, relecture croisée. Chacun doit pouvoir expliquer tout le
  code à l'oral.

## Si ça ne marche pas

Périmètre réduit livré quand même :

- le backtest, les seuils calibrés et le scénario conçu mesuré en local, avec le tableau avant/après.
  C'est le cœur de la question.
- une planification minimale : crontab quotidienne avec code de sortie journalisé (stretch du TP6), sans
  Pushgateway ni alerte Prometheus.
- si la VM est injoignable : mesures sur la pile compose locale, avec le même protocole, et l'écart
  signalé dans le README.

Limite connue dès maintenant : le backtest porte sur les données du simulateur. Sur le vrai flux GBFS,
il faudra le refaire une fois que la collecte aura accumulé plusieurs semaines.
