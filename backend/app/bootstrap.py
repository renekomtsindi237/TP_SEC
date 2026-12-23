"""Initialisation de l'environnement de démonstration (conteneur) : secrets, administrateur, établissement,
référent et clé de démonstration. Idempotent : ne recrée rien si la base contient déjà un établissement.

Écrit dans le volume de données :
  secrets.env : secrets du serveur (créés une fois, aléatoires)
  demo.json   : code d'établissement et identifiants de démonstration, lus par la console du référent

DÉMONSTRATION UNIQUEMENT : ces fichiers contiennent des secrets en clair, dont la clé privée du référent.
"""
from __future__ import annotations

import base64
import hashlib
import json
import os
import secrets
import sys

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey
from sqlalchemy import select

from . import clock
from .config import Settings
from .db import Base, make_engine, make_session_factory, migrate
from .models import Establishment, ReferentKey, Staff
from .security import hash_password, new_totp_secret, new_uuid
from .services import ensure_blob_dir, join_code_hash, new_join_code


def b64(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def fingerprint(public_key: bytes) -> str:
    """BLAKE2b-256, 16 premiers octets en hexadécimal majuscule, groupes de 4 (identique à l'application)."""
    hexa = hashlib.blake2b(public_key, digest_size=32).digest()[:16].hex().upper()
    return " ".join(hexa[i:i + 4] for i in range(0, len(hexa), 4))


def load_or_create_secrets(path: str) -> dict[str, str]:
    if not os.path.exists(path):
        lines = [f"SENTINELLE_{k}={secrets.token_urlsafe(48)}"
                 for k in ("REFERENT_JWT_SECRET", "ADMIN_JWT_SECRET", "SERVER_SECRET")]
        with open(path, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
        os.chmod(path, 0o600)
    values = {}
    for line in open(path, encoding="utf-8"):
        if "=" in line:
            k, v = line.strip().split("=", 1)
            values[k] = v
    return values


def run(data_dir: str) -> dict:
    os.makedirs(data_dir, exist_ok=True)
    values = load_or_create_secrets(os.path.join(data_dir, "secrets.env"))
    settings = Settings(
        database_url=os.environ.get("SENTINELLE_DATABASE_URL", f"sqlite:///{data_dir}/sentinelle.db"),
        blob_dir=os.environ.get("SENTINELLE_BLOB_DIR", f"{data_dir}/blobs"),
        referent_jwt_secret=values["SENTINELLE_REFERENT_JWT_SECRET"],
        admin_jwt_secret=values["SENTINELLE_ADMIN_JWT_SECRET"],
        server_secret=values["SENTINELLE_SERVER_SECRET"],
    )
    engine = make_engine(settings.database_url)
    Base.metadata.create_all(engine)
    migrate(engine)
    ensure_blob_dir(settings)
    demo_path = os.path.join(data_dir, "demo.json")
    factory = make_session_factory(engine)
    with factory() as db:
        if db.execute(select(Establishment)).first() is not None and os.path.exists(demo_path):
            return json.load(open(demo_path, encoding="utf-8"))

        priv = X25519PrivateKey.generate()
        secret = priv.private_bytes(serialization.Encoding.Raw, serialization.PrivateFormat.Raw,
                                    serialization.NoEncryption())
        pub = priv.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
        code = new_join_code()
        est_id = new_uuid()
        name = "Lycée de démonstration"
        ref = {"email": "referent@demo.exemple.org", "password": "Referent-demo-2026!", "totp_secret": new_totp_secret()}
        adm = {"email": "admin@demo.exemple.org", "password": "Admin-demo-2026!!", "totp_secret": new_totp_secret()}
        db.add(Establishment(id=est_id, name=name, join_code_hash=join_code_hash(settings.server_secret, code),
                             referent_pub=pub, created_at=clock.now()))
        db.flush()
        db.add(ReferentKey(id=new_uuid(), establishment_id=est_id, pub=pub, rank=1, created_at=clock.round_to_hour(clock.now())))
        db.add(Staff(id=new_uuid(), role="referent", email=ref["email"], establishment_id=est_id,
                     password_hash=hash_password(ref["password"]), totp_secret=ref["totp_secret"],
                     totp_confirmed=True, active=True, created_at=clock.now()))
        db.add(Staff(id=new_uuid(), role="admin", email=adm["email"], password_hash=hash_password(adm["password"]),
                     totp_secret=adm["totp_secret"], totp_confirmed=True, active=True, created_at=clock.now()))
        db.commit()
        demo = {"establishment_id": est_id, "establishment_name": name, "join_code": code,
                "referent": {**ref, "secret_key": b64(secret), "public_key": b64(pub),
                             "fingerprint": fingerprint(pub)},
                "admin": adm}
        with open(demo_path, "w", encoding="utf-8") as fh:
            json.dump(demo, fh, indent=1, ensure_ascii=False)
        os.chmod(demo_path, 0o644)
        return demo


if __name__ == "__main__":
    info = run(sys.argv[1] if len(sys.argv) > 1 else "/data")
    print(f"Établissement : {info['establishment_name']} · code {info['join_code']}", flush=True)
