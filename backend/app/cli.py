"""Création du premier administrateur : python -m app.cli create-admin <email>
Le mot de passe est lu sur l'entrée standard (jamais en argument) ; le secret TOTP est affiché une fois."""
from __future__ import annotations

import getpass
import sys

from . import clock
from .config import Settings
from .db import Base, make_engine, make_session_factory
from .models import Staff
from .security import hash_password, new_totp_secret, new_uuid, password_ok, totp_uri


def create_admin(session_factory, email: str, password: str) -> tuple[str, str]:
    if not password_ok(password):
        raise ValueError("mot de passe trop faible (12 caractères minimum)")
    secret = new_totp_secret()
    with session_factory() as db:
        db.add(Staff(id=new_uuid(), role="admin", email=email.lower(), password_hash=hash_password(password),
                     totp_secret=secret, totp_confirmed=True, active=True, created_at=clock.now()))
        db.commit()
    return secret, totp_uri(secret, email)


def main(argv: list[str]) -> int:
    if len(argv) != 3 or argv[1] != "create-admin":
        print("usage : python -m app.cli create-admin <email>")
        return 2
    settings = Settings.from_env()
    engine = make_engine(settings.database_url)
    Base.metadata.create_all(engine)
    secret, uri = create_admin(make_session_factory(engine), argv[2], getpass.getpass("Mot de passe : "))
    print(f"Secret TOTP (à enregistrer maintenant, non réaffiché) : {secret}\n{uri}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
