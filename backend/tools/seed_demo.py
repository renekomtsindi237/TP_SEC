"""Prépare une base de démonstration ou de test : administrateur, établissement, référent actif.

    python tools/seed_demo.py            (variables SENTINELLE_* requises, voir .env.example)

Affiche en JSON le code d'établissement et les identifiants du référent. Pour les essais automatiques
avec l'application, le script génère aussi une clé X25519 de référent ; en vrai déploiement, la clé est
créée par l'espace du référent (Bloc 4) lors de l'activation et ne quitte jamais son appareil.
Ne jamais utiliser ce script en production : il affiche des secrets.
"""
from __future__ import annotations

import base64
import json
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from cryptography.hazmat.primitives import serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey  # noqa: E402

from app import clock  # noqa: E402
from app.config import Settings  # noqa: E402
from app.db import Base, make_engine, make_session_factory  # noqa: E402
from app import models  # noqa: E402,F401
from app.models import Establishment, Staff  # noqa: E402
from app.security import hash_password, new_totp_secret, new_uuid  # noqa: E402
from app.services import join_code_hash, new_join_code, ensure_blob_dir  # noqa: E402


def b64(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def main() -> None:
    settings = Settings.from_env()
    engine = make_engine(settings.database_url)
    Base.metadata.create_all(engine)
    ensure_blob_dir(settings)
    factory = make_session_factory(engine)

    priv = X25519PrivateKey.generate()
    secret_raw = priv.private_bytes(serialization.Encoding.Raw, serialization.PrivateFormat.Raw,
                                    serialization.NoEncryption())
    pub_raw = priv.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    code = new_join_code()
    password = "Mot-de-passe-de-demo-2026"
    suffix = new_uuid()[:8]
    totp = new_totp_secret()
    est_id = new_uuid()
    with factory() as db:
        db.add(Establishment(id=est_id, name=f"Établissement de démonstration {suffix}",
                             join_code_hash=join_code_hash(settings.server_secret, code),
                             referent_pub=pub_raw, created_at=clock.now()))
        db.flush()
        db.add(Staff(id=new_uuid(), role="referent", email=f"referent-{suffix}@demo.exemple.org",
                     establishment_id=est_id, password_hash=hash_password(password), totp_secret=totp,
                     totp_confirmed=True, active=True, created_at=clock.now()))
        db.commit()
    print(json.dumps({"join_code": code, "referent_email": f"referent-{suffix}@demo.exemple.org",
                      "referent_password": password, "referent_totp_secret": totp,
                      "referent_secret_key": b64(secret_raw), "referent_public_key": b64(pub_raw)}))


if __name__ == "__main__":
    main()
