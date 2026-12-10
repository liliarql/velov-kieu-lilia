"""Copie une version du registre MLflow d'un serveur à un autre (ex. registre du poste -> VM).

Le run source est recréé à l'identique dans le registre cible : paramètres, métriques, tags, modèle
MLflow (`model/`) et paquet de déploiement (`package/` : model.joblib + metadata.json, celui que lit
velov.export). La nouvelle version reçoit le même alias et des tags qui renvoient à la source.
L'empreinte du paquet est vérifiée avant toute écriture : un artefact altéré n'est jamais copié.

    # depuis la racine du dépôt, registre source local, registre cible par tunnel SSH :
    ssh -N -L 5000:127.0.0.1:5000 <user>@<ip-vm> &
    python scripts/copier_version_registre.py --source sqlite:///mlflow.db \\
        --cible http://127.0.0.1:5000 --alias champion
"""

from __future__ import annotations

import argparse
import json
import tempfile
from pathlib import Path

import mlflow
from mlflow import MlflowClient

from velov.tracking import EXPERIMENT, MODEL_NAME
from velov.train import METADATA_FILENAME, sha256_of


def copier(source: str, cible: str, alias: str) -> dict:
    src = MlflowClient(tracking_uri=source)
    version = src.get_model_version_by_alias(MODEL_NAME, alias)
    run = src.get_run(version.run_id)

    with tempfile.TemporaryDirectory() as tmp:
        mlflow.set_tracking_uri(source)
        model_dir = mlflow.artifacts.download_artifacts(run_id=version.run_id, artifact_path="model", dst_path=tmp)
        package_dir = Path(
            mlflow.artifacts.download_artifacts(run_id=version.run_id, artifact_path="package", dst_path=tmp)
        )
        metadata = json.loads((package_dir / METADATA_FILENAME).read_text(encoding="utf-8"))
        if sha256_of(package_dir / metadata["artifact"]["file"]) != metadata["artifact"]["sha256"]:
            raise RuntimeError(f"Empreinte invalide pour {MODEL_NAME} v{version.version} : copie refusée")

        mlflow.set_tracking_uri(cible)
        mlflow.set_experiment(EXPERIMENT)
        with mlflow.start_run(run_name=run.info.run_name) as nouveau:
            mlflow.log_params(run.data.params)
            mlflow.log_metrics(run.data.metrics)
            mlflow.set_tags({k: v for k, v in run.data.tags.items() if not k.startswith("mlflow.")})
            mlflow.set_tags({"copie_de_run": version.run_id, "copie_de_version": str(version.version)})
            mlflow.log_artifacts(model_dir, artifact_path="model")
            mlflow.log_artifacts(str(package_dir), artifact_path="package")

    dst = MlflowClient(tracking_uri=cible)
    copie = mlflow.register_model(f"runs:/{nouveau.info.run_id}/model", MODEL_NAME)
    dst.set_registered_model_alias(MODEL_NAME, alias, copie.version)
    tags = {**version.tags, "copie_de_run": version.run_id, "copie_de_version": str(version.version)}
    for key, value in tags.items():
        dst.set_model_version_tag(MODEL_NAME, copie.version, key, value)
    return {
        "source": f"{MODEL_NAME} v{version.version} (run {version.run_id})",
        "cible": f"{MODEL_NAME} v{copie.version} (run {nouveau.info.run_id})",
        "alias": alias,
        "sha256": metadata["artifact"]["sha256"],
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Copie une version du registre MLflow vers un autre serveur.")
    parser.add_argument("--source", required=True, help="registre source, ex. sqlite:///mlflow.db")
    parser.add_argument("--cible", required=True, help="registre cible, ex. http://127.0.0.1:5000")
    parser.add_argument("--alias", default="champion")
    args = parser.parse_args()
    print(json.dumps(copier(args.source, args.cible, args.alias), indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
