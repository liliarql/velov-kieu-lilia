# Model card : velov-availability

> Template à compléter par le binôme. Mettez-la à jour à chaque nouvelle version du modèle.
> Inspirée de Mitchell et al., "Model Cards for Model Reporting" (2019).

## 1. Identité
- Nom / version :
- Date d'entraînement :
- Responsables (binôme) :
- Emplacement de l'artefact (fichier, registre, image) :

## 2. Usage prévu
- Ce que le modèle prédit :
- Utilisateurs et décisions alimentées :
- Usages hors périmètre (ce qu'il ne faut PAS faire avec ce modèle) :

## 3. Données
- Source, période couverte, volume :
- Découpage entraînement / test (et pourquoi temporel) :
- Limites connues (stations absentes, événements exceptionnels, météo...) :

## 4. Performance
| Métrique | Modèle | Baseline (persistance) | Seuil d'acceptation |
|---|---|---|---|
| MAE (vélos) | | | |

- Performance par segment (heure de pointe, week-end, station) :

## 5. Contrat d'entrée / sortie
- Champs d'entrée, types, bornes :
- Sortie et unité :
- Comportement sur entrée inconnue (nouvelle station...) :

## 6. Risques et limites
- Dérive attendue (saisonnalité, travaux, nouvelles stations) :
- Données personnelles : oui / non, justification :

## 7. Exploitation
- Latence cible :
- Fréquence de réentraînement prévue :
- Lien vers le runbook :


## 8. Limites et données — revue TP8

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
