# ADR-0004 : Clé d’API et gestion des secrets du déploiement

- Statut : accepté pour le périmètre pédagogique TP8
- Date : 10/12/2026
- Auteurs : binôme B11

## Contexte

L’API sert des prédictions H+1 à un client applicatif connu, sans comptes utilisateurs.
Nous devons refuser les appels métier anonymes, ne publier aucun secret dans Git ou l’image,
et limiter les permissions AWS. La VM utilise le proxy HTTPS ; Fargate injecte la clé au
démarrage. Cette décision décrit le code, pas une certification du déploiement réel.

## Options envisagées

| Choix | Avantages | Inconvénients |
|---|---|---|
| Clé d’API partagée | Simple pour un client serveur et testable en 401/200 | Secret porteur : quiconque le détient peut appeler ; pas d’identité utilisateur ni de révocation par utilisateur |
| OAuth2/OIDC | Identités et jetons limités dans le temps, scopes possibles | Fournisseur d’identité et validation des jetons à exploiter ; disproportionné pour le client pédagogique actuel |
| mTLS | Authentification du client par certificat | Distribution, renouvellement et révocation des certificats ; configuration TLS supplémentaire |
| Secrets Manager | Injection native ECS et gestion des versions du secret | Coût et permissions à gérer ; une nouvelle valeur exige de renouveler les tâches |
| SSM Parameter Store SecureString | Stockage chiffré et intégration ECS possibles | Alternative valable ; gestion de la rotation à organiser également, sans avantage décisif pour ce TP |

## Décision

Nous retenons une clé par environnement, envoyée dans `X-API-Key`, pour les routes
`/v1/predict` et `/v1/predict/batch`. La comparaison utilise `secrets.compare_digest` ;
une clé absente ou incorrecte produit 401. Sans `API_KEY` configurée, l’API refuse de démarrer.
`/health`, `/ready`, `/v1/model` et `/metrics` restent sans clé au niveau FastAPI : les deux
premières sont des sondes, les métadonnées permettent d’identifier le modèle. Le proxy VM
bloque `/metrics` à l’extérieur ; sur Fargate, sa portée dépend du security group.

Sur la VM, la clé vient du `.env` non versionné. Sur Fargate, Secrets Manager stocke la clé,
la task definition référence son ARN et le rôle d’exécution autorise `GetSecretValue` sous
`velov/<binôme>/*`. Ce périmètre couvre les secrets du binôme, pas uniquement un ARN unique.
Le rôle de tâche, distinct, ne reçoit que la lecture S3 sous `models/*` et le listing associé.
Terraform utilise une valeur éphémère et un attribut write-only pour ne pas enregistrer la
valeur générée dans le state (voir [secrets.tf](../../infra/secrets.tf)).

Le bucket modèle bloque les accès publics, conserve les versions et refuse le transport HTTP.
Les résultats de simulation IAM et du refus HTTP figurent dans le [README](../../README.md#tp8--étape-4--sécurisation-iam-et-s3).
La simulation prévue par le TP suffit à sa preuve de permissions ; aucun appel d’écriture
réel depuis le conteneur n’est une condition supplémentaire du Must.

## Conséquences

- Rotation et incident « clé divulguée » : [runbook](../runbook.md#10-incident-clé-divulguée-tp8).
- La clé est un secret porteur, pas du chiffrement : ne pas la transmettre sur un réseau
  non maîtrisé en HTTP. Le déploiement Fargate actuel n’a pas de terminaison TLS dans Terraform ;
  son accès direct ne doit pas être présenté comme un service HTTPS de production.
- Ni limite de débit par clé, ni authentification individuelle, ni rotation automatique ne
  sont implémentées. Une clé valide ne prouve pas l’identité de l’utilisateur final.
- La rotation cloud impose un nouveau déploiement et la fin des anciennes tâches ; pendant
  le remplacement, deux générations peuvent coexister. La vérification finale est obligatoire.
- L’arrivée de trajets d’abonnés exige une revue des données et des accès, décrite dans la
  [model card](../model_card.md#9-limites-et-données--revue-tp8).

## Ce qui ferait changer d’avis

- Des utilisateurs finaux ou un client mobile feraient retenir OAuth2/OIDC : une clé globale
  embarquée dans une application distribuée ne reste pas secrète. Pour des échanges interservices
  exigeant une identité machine, réévaluer mTLS. Réévaluer Parameter Store selon coût et exploitation.
