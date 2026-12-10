"""Clé d'API (TP8, étape 2) : l'API refuse les inconnus sur les routes métier."""

import pytest
from fastapi.testclient import TestClient


def test_predict_without_key_is_401(anonymous_client, valid_payload):
    r = anonymous_client.post("/v1/predict", json=valid_payload)
    assert r.status_code == 401
    assert r.headers["WWW-Authenticate"] == "ApiKey"


def test_predict_with_wrong_key_is_401(anonymous_client, valid_payload):
    r = anonymous_client.post("/v1/predict", json=valid_payload, headers={"X-API-Key": "mauvaise-cle"})
    assert r.status_code == 401


def test_predict_with_right_key_is_200(anonymous_client, valid_payload, api_key):
    r = anonymous_client.post("/v1/predict", json=valid_payload, headers={"X-API-Key": api_key})
    assert r.status_code == 200


def test_batch_is_protected_too(anonymous_client, valid_payload, api_key):
    body = {"items": [valid_payload]}
    assert anonymous_client.post("/v1/predict/batch", json=body).status_code == 401
    r = anonymous_client.post("/v1/predict/batch", json=body, headers={"X-API-Key": api_key})
    assert r.status_code == 200


def test_key_is_checked_before_the_payload(anonymous_client):
    # Un inconnu n'apprend rien du contrat : 401, pas 422, même avec un corps invalide.
    assert anonymous_client.post("/v1/predict", json={"foo": 1}).status_code == 401


@pytest.mark.parametrize("route", ["/health", "/ready", "/v1/model"])
def test_public_routes_answer_without_key(anonymous_client, route):
    assert anonymous_client.get(route).status_code == 200


@pytest.mark.parametrize("value", [None, ""])
def test_api_refuses_to_start_without_key(model_dir, monkeypatch, value):
    monkeypatch.setenv("MODEL_DIR", str(model_dir))
    if value is None:
        monkeypatch.delenv("API_KEY")
    else:
        monkeypatch.setenv("API_KEY", value)
    from velov.api.main import app

    with pytest.raises(RuntimeError, match="API_KEY"), TestClient(app):
        pass
