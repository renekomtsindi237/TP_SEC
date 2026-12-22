import pyotp
import pytest

from conftest import (ADMIN_EMAIL, ADMIN_PASSWORD, REF_PASSWORD, bearer, make_establishment, staff_login,
                      totp_code)


def test_login_requires_mfa(client, ref_a):
    r = client.post("/v1/referent/auth/login", json={"email": ref_a.email, "password": REF_PASSWORD})
    assert r.status_code == 200 and set(r.json()) == {"mfa_token"}  # pas de jeton d'accès avant le TOTP
    # le jeton MFA n'ouvre aucune route
    assert client.get("/v1/referent/cases", headers={"Authorization": f"Bearer {r.json()['mfa_token']}"}).status_code == 401


def test_login_failures_are_indistinguishable(client, ref_a):
    wrong = client.post("/v1/referent/auth/login", json={"email": ref_a.email, "password": "mauvais-mot-de-passe"})
    ghost = client.post("/v1/referent/auth/login", json={"email": "inconnu@ecole.org", "password": "mauvais-mot-de-passe"})
    assert wrong.status_code == ghost.status_code == 401
    assert wrong.json()["title"] == ghost.json()["title"]


def test_wrong_totp_rejected(client, ref_a):
    r = client.post("/v1/referent/auth/login", json={"email": ref_a.email, "password": REF_PASSWORD})
    bad = client.post("/v1/referent/auth/mfa", json={"mfa_token": r.json()["mfa_token"], "code": "000000"})
    assert bad.status_code == 401


def test_totp_replay_rejected(client, ref_a, clock_totp):
    code = totp_code(ref_a.secret, clock_totp)
    for expected in (200, 401):
        r = client.post("/v1/referent/auth/login", json={"email": ref_a.email, "password": REF_PASSWORD})
        out = client.post("/v1/referent/auth/mfa", json={"mfa_token": r.json()["mfa_token"], "code": code})
        assert out.status_code == expected


def test_progressive_lockout(client, ref_a, clock_totp):
    for _ in range(5):
        client.post("/v1/referent/auth/login", json={"email": ref_a.email, "password": "mauvais-mot-de-passe"})
    # même avec le bon mot de passe, le compte est verrouillé
    r = client.post("/v1/referent/auth/login", json={"email": ref_a.email, "password": REF_PASSWORD})
    assert r.status_code == 401


def test_lockout_expires(client, ref_a, db, clock_totp):
    from datetime import timedelta
    from sqlalchemy import select
    from app.models import Staff
    for _ in range(5):
        client.post("/v1/referent/auth/login", json={"email": ref_a.email, "password": "mauvais-mot-de-passe"})
    staff = db.execute(select(Staff).where(Staff.email == ref_a.email)).scalar_one()
    assert staff.locked_until is not None
    staff.locked_until = staff.locked_until - timedelta(hours=2)
    db.commit()
    staff_login(client, "referent", ref_a.email, REF_PASSWORD, ref_a.secret, clock_totp)


def test_refresh_rotation_and_reuse_detection(client, ref_a, clock_totp):
    tokens = staff_login(client, "referent", ref_a.email, REF_PASSWORD, ref_a.secret, clock_totp)
    r1 = client.post("/v1/referent/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    assert r1.status_code == 200 and r1.json()["refresh_token"] != tokens["refresh_token"]
    # rejeu de l'ancien jeton : refus ET révocation de toute la famille
    assert client.post("/v1/referent/auth/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401
    assert client.post("/v1/referent/auth/refresh", json={"refresh_token": r1.json()["refresh_token"]}).status_code == 401


def test_logout_revokes_family(client, ref_a, clock_totp):
    tokens = staff_login(client, "referent", ref_a.email, REF_PASSWORD, ref_a.secret, clock_totp)
    assert client.post("/v1/referent/auth/logout", json={"refresh_token": tokens["refresh_token"]}).status_code == 200
    assert client.post("/v1/referent/auth/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401


def test_refresh_token_not_valid_on_other_surface(client, ref_a, admin, clock_totp):
    tokens = staff_login(client, "referent", ref_a.email, REF_PASSWORD, ref_a.secret, clock_totp)
    assert client.post("/v1/admin/auth/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401


def test_referent_cannot_login_on_admin_surface(client, ref_a):
    r = client.post("/v1/admin/auth/login", json={"email": ref_a.email, "password": REF_PASSWORD})
    assert r.status_code == 401


def test_access_token_expiry(client, ref_a, clock_totp, settings, monkeypatch):
    from app import security
    tokens = staff_login(client, "referent", ref_a.email, REF_PASSWORD, ref_a.secret, clock_totp)
    import jwt as pyjwt
    real = pyjwt.api_jwt.datetime
    # jeton déjà expiré
    expired = security.encode_jwt(settings.referent_jwt_secret, issuer="sentinelle", audience="referent",
                                  subject="x", ttl_s=-5)
    assert client.get("/v1/referent/cases", headers={"Authorization": f"Bearer {expired}"}).status_code == 401


def test_forged_tokens_rejected(client, ref_a):
    import jwt
    for tok in ("abc", "a.b.c", jwt.encode({"sub": ref_a.referent_id, "aud": "referent"}, "x" * 40, algorithm="HS256")):
        assert client.get("/v1/referent/cases", headers={"Authorization": f"Bearer {tok}"}).status_code == 401


def test_invitation_single_use_and_weak_password(client, admin, clock_totp):
    est = client.post("/v1/admin/establishments", json={"name": "Lycée Z"}, headers=admin).json()
    inv = client.post(f"/v1/admin/establishments/{est['id']}/referents:invite", json={"email": "z@ecole.org"},
                      headers=admin).json()
    from conftest import b64
    pub = b64(b"\x05" * 32)
    weak = client.post("/v1/referent/activation", json={"invitation_token": inv["invitation_token"],
                                                        "password": "court", "referent_pub": pub})
    assert weak.status_code == 422
    ok = client.post("/v1/referent/activation", json={"invitation_token": inv["invitation_token"],
                                                      "password": REF_PASSWORD, "referent_pub": pub})
    assert ok.status_code == 200
    clock_totp["t"] += 31
    code = pyotp.TOTP(ok.json()["totp_secret"]).at(clock_totp["t"])
    assert client.post("/v1/referent/activation/confirm",
                       json={"invitation_token": inv["invitation_token"], "code": "000000"}).status_code == 401
    assert client.post("/v1/referent/activation/confirm",
                       json={"invitation_token": inv["invitation_token"], "code": code}).status_code == 200
    again = client.post("/v1/referent/activation", json={"invitation_token": inv["invitation_token"],
                                                         "password": REF_PASSWORD, "referent_pub": pub})
    assert again.status_code == 404  # invitation consommée


def test_unknown_invitation_and_key_conflict(client, admin, ref_a):
    from conftest import b64
    assert client.post("/v1/referent/activation", json={"invitation_token": "x" * 20, "password": REF_PASSWORD,
                                                        "referent_pub": b64(b"\x01" * 32)}).status_code == 404
    inv = client.post(f"/v1/admin/establishments/{ref_a.est_id}/referents:invite",
                      json={"email": "second@ecole.org"}, headers=admin).json()
    clash = client.post("/v1/referent/activation", json={"invitation_token": inv["invitation_token"],
                                                         "password": REF_PASSWORD, "referent_pub": b64(b"\x09" * 32)})
    assert clash.status_code == 409  # une seule clé publique par établissement


def test_duplicate_invite_conflict(client, admin, ref_a):
    r = client.post(f"/v1/admin/establishments/{ref_a.est_id}/referents:invite", json={"email": ref_a.email}, headers=admin)
    assert r.status_code == 409
