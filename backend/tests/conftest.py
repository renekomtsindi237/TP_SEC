from __future__ import annotations

import base64
import hashlib
import os
import secrets
import uuid
from dataclasses import dataclass

import pyotp
import pytest
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives import serialization
from fastapi.testclient import TestClient

from app import security
from app.cli import create_admin
from app.config import Settings
from app.db import make_engine, make_session_factory
from app.main import create_app

ADMIN_EMAIL = "admin@exemple.org"
ADMIN_PASSWORD = "Un-mot-de-passe-solide-42"
REF_PASSWORD = "Autre-mot-de-passe-solide-7"


def b64(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


@pytest.fixture
def settings(tmp_path):
    return Settings(database_url="sqlite://", blob_dir=str(tmp_path / "blobs"),
                    referent_jwt_secret="r" * 40, admin_jwt_secret="a" * 40, server_secret="s" * 40,
                    pow_bits=8, cases_per_hour_per_ip=1000, bundle_per_min_per_ip=1000,
                    case_auth_per_min=1000, staff_login_per_min_per_ip=1000)


@pytest.fixture
def clock_totp(monkeypatch):
    """Temps TOTP contrôlé : chaque code ne sert qu'une fois (anti-rejeu), on avance de 31 s."""
    state = {"t": 1_800_000_000.0}
    monkeypatch.setattr(security, "_totp_time", lambda: state["t"])
    return state


@pytest.fixture
def app(settings, clock_totp):
    engine = make_engine(settings.database_url)
    application = create_app(settings, engine)
    create_admin(make_session_factory(engine), ADMIN_EMAIL, ADMIN_PASSWORD)
    application.state.admin_totp_secret = None
    return application


@pytest.fixture
def client(app):
    return TestClient(app, raise_server_exceptions=False)


@pytest.fixture
def db(app):
    with app.state.session_factory() as session:
        yield session


def totp_code(secret: str, clock_totp) -> str:
    clock_totp["t"] += 31
    return pyotp.TOTP(secret).at(clock_totp["t"])


def staff_login(client, prefix: str, email: str, password: str, secret: str, clock_totp):
    r = client.post(f"/v1/{prefix}/auth/login", json={"email": email, "password": password})
    assert r.status_code == 200, r.text
    r = client.post(f"/v1/{prefix}/auth/mfa", json={"mfa_token": r.json()["mfa_token"],
                                                    "code": totp_code(secret, clock_totp)})
    assert r.status_code == 200, r.text
    return r.json()


def bearer(tokens) -> dict:
    return {"Authorization": f"Bearer {tokens['access_token']}"}


@pytest.fixture
def admin_secret(db):
    from sqlalchemy import select
    from app.models import Staff
    return db.execute(select(Staff).where(Staff.email == ADMIN_EMAIL)).scalar_one().totp_secret


@pytest.fixture
def admin(client, admin_secret, clock_totp):
    tokens = staff_login(client, "admin", ADMIN_EMAIL, ADMIN_PASSWORD, admin_secret, clock_totp)
    return bearer(tokens)


@dataclass
class Referent:
    email: str
    secret: str
    est_id: str
    join_code: str
    priv: X25519PrivateKey
    pub: bytes
    referent_id: str


def raw_pub(priv: X25519PrivateKey) -> bytes:
    return priv.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)


def make_establishment(client, admin, clock_totp, name="Lycée A", email="ref-a@ecole.org") -> Referent:
    r = client.post("/v1/admin/establishments", json={"name": name}, headers=admin)
    assert r.status_code == 201, r.text
    est = r.json()
    r = client.post(f"/v1/admin/establishments/{est['id']}/referents:invite", json={"email": email},
                    headers=admin)
    assert r.status_code == 201, r.text
    inv = r.json()
    priv = X25519PrivateKey.generate()
    pub = raw_pub(priv)
    r = client.post("/v1/referent/activation", json={"invitation_token": inv["invitation_token"],
                                                     "password": REF_PASSWORD, "referent_pub": b64(pub)})
    assert r.status_code == 200, r.text
    secret = r.json()["totp_secret"]
    clock_totp["t"] += 31
    r = client.post("/v1/referent/activation/confirm",
                    json={"invitation_token": inv["invitation_token"],
                          "code": pyotp.TOTP(secret).at(clock_totp["t"])})
    assert r.status_code == 200, r.text
    return Referent(email, secret, est["id"], est["join_code"], priv, pub, inv["referent_id"])


@pytest.fixture
def ref_a(client, admin, clock_totp):
    return make_establishment(client, admin, clock_totp)


@pytest.fixture
def ref_b(client, admin, clock_totp):
    return make_establishment(client, admin, clock_totp, "Collège B", "ref-b@ecole.org")


@pytest.fixture
def ref_a_headers(client, ref_a, clock_totp):
    return bearer(staff_login(client, "referent", ref_a.email, REF_PASSWORD, ref_a.secret, clock_totp))


@pytest.fixture
def ref_b_headers(client, ref_b, clock_totp):
    return bearer(staff_login(client, "referent", ref_b.email, REF_PASSWORD, ref_b.secret, clock_totp))


# --- Client élève simulé (chiffrement de test, jamais utilisé en production) -------------

def solve_pow(challenge: str, bits: int) -> int:
    counter = 0
    while True:
        digest = hashlib.sha256(f"{challenge}:{counter}".encode()).digest()
        if int.from_bytes(digest, "big") >> (256 - bits) == 0:
            return counter
        counter += 1


def seal(key: bytes, case_id: str, direction: str, seq: int, plaintext: bytes) -> dict:
    nonce = secrets.token_bytes(24)
    aad = f"1|{case_id}|{direction}|{seq}".encode()
    ct = ChaCha20Poly1305(key).encrypt(nonce[:12], plaintext, aad)
    return {"version": 1, "direction": direction, "seq": seq, "nonce": b64(nonce), "ciphertext": b64(ct)}


@dataclass
class Student:
    case_id: str
    token: bytes
    key: bytes
    headers: dict


def open_case(client, ref: Referent, text: bytes = b"MARQUEUR-CLAIR-SECRET") -> Student:
    r = client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": ref.join_code})
    assert r.status_code == 200, r.text
    bundle = r.json()
    key = secrets.token_bytes(32)  # clé de test : le vrai protocole dérive via ECDH (Bloc 1)
    case_id = str(uuid.uuid4())
    token = secrets.token_bytes(32)
    body = {"case_id": case_id, "lookup_token": b64(token), "client_pub": b64(secrets.token_bytes(32)),
            "envelope": seal(key, case_id, "e2r", 0, text),
            "pow": {"challenge": bundle["pow_challenge"],
                    "counter": solve_pow(bundle["pow_challenge"], bundle["pow_bits"])}}
    r = client.post("/v1/public/cases", json=body, headers={"X-Join-Code": ref.join_code})
    assert r.status_code == 201, r.text
    return Student(case_id, token, key, {"Authorization": f"Case {case_id}.{b64(token)}"})
