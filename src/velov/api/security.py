"""Authentification par clé d'API (TP8, étape 2).

Le client envoie sa clé dans l'en-tête X-API-Key ; elle est comparée à la variable
d'environnement API_KEY, sans valeur par défaut :
    - sur la VM, API_KEY vient du .env (jamais commité) via compose.yaml ;
    - sur Fargate, ECS l'injecte depuis Secrets Manager (la définition de tâche ne contient
      que l'ARN du secret, pas la valeur).

Routes protégées : /v1/predict et /v1/predict/batch (elles calculent et écrivent en base).
Routes publiques : /health, /ready (sondes de l'orchestrateur), /v1/model (métadonnées du
modèle, sans donnée sensible), /metrics (Prometheus). Décision : docs/adr/0004-securite.md.
"""

from __future__ import annotations

import os
import secrets

from fastapi import Header, HTTPException

API_KEY_ENV = "API_KEY"


def check_configured() -> None:
    """Refuse de démarrer sans clé : une API déployée sans clé doit échouer bruyamment.

    Appelée dans le lifespan : uvicorn s'arrête au lieu de servir une API mal configurée.
    """
    if not os.environ.get(API_KEY_ENV):
        raise RuntimeError(f"{API_KEY_ENV} absente ou vide : l'API refuse de démarrer sans clé")


def require_key(x_api_key: str | None = Header(default=None)) -> None:
    """Dépendance FastAPI : 401 si l'en-tête X-API-Key manque ou ne correspond pas.

    La variable est lue à chaque appel (pas au chargement du module) : les tests la fixent avec
    monkeypatch.setenv, et une rotation ne demande qu'un redémarrage. compare_digest compare en
    temps constant : la durée de la réponse ne révèle pas combien de caractères sont justes.
    """
    expected = os.environ[API_KEY_ENV]  # KeyError si absente : voulu (check_configured l'évite au démarrage)
    if x_api_key is None or not secrets.compare_digest(x_api_key.encode(), expected.encode()):
        raise HTTPException(
            status_code=401,
            detail="clé absente ou invalide",
            headers={"WWW-Authenticate": "ApiKey"},
        )
