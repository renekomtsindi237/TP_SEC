"""Rotation des clés du référent : chaque dossier est lié à la clé en vigueur à sa création ;
rotation et destruction exigent un code TOTP frais ; une clé détruite ne sert plus jamais."""
import secrets

from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey

from conftest import REF_PASSWORD, b64, bearer, open_case, raw_pub, seal, solve_pow, staff_login, totp_code


def _new_pub() -> bytes:
    return raw_pub(X25519PrivateKey.generate())


def _rotate(client, hdr, ref, clock_totp, pub=None):
    pub = pub or _new_pub()
    r = client.post("/v1/referent/keys/rotate", json={"new_pub": b64(pub), "code": totp_code(ref.secret, clock_totp)}, headers=hdr)
    return pub, r


def test_new_cases_are_pinned_to_the_key_of_their_epoch(client, ref_a, ref_a_headers, clock_totp):
    s1 = open_case(client, ref_a)
    pub2, r = _rotate(client, ref_a_headers, ref_a, clock_totp)
    assert r.status_code == 201 and r.json()["current"] is True
    s2 = open_case(client, ref_a)
    d1 = client.get(f"/v1/referent/cases/{s1.case_id}", headers=ref_a_headers).json()
    d2 = client.get(f"/v1/referent/cases/{s2.case_id}", headers=ref_a_headers).json()
    assert d1["referent_pub"] == b64(ref_a.pub) and d2["referent_pub"] == b64(pub2)
    # le bundle propose la nouvelle clé ; l'élève retrouve la clé de SON dossier avec son jeton
    assert client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": ref_a.join_code}).json()["referent_pub"] == b64(pub2)
    assert client.get(f"/v1/public/cases/{s1.case_id}/messages", headers=s1.headers).json()["referent_pub"] == b64(ref_a.pub)
    keys = client.get("/v1/referent/keys", headers=ref_a_headers).json()["items"]
    assert [k["current"] for k in keys] == [False, True] and keys[0]["cases"] == {"new": 1} and keys[1]["cases"] == {"new": 1}


def test_rotation_requires_a_fresh_totp_and_never_reuses_a_key(client, ref_a, ref_a_headers, clock_totp):
    pub = _new_pub()
    r = client.post("/v1/referent/keys/rotate", json={"new_pub": b64(pub), "code": "000000"}, headers=ref_a_headers)
    assert r.status_code == 401
    _, ok = _rotate(client, ref_a_headers, ref_a, clock_totp, pub)
    assert ok.status_code == 201
    _, again = _rotate(client, ref_a_headers, ref_a, clock_totp, pub)  # même clé
    assert again.status_code == 409
    _, old = _rotate(client, ref_a_headers, ref_a, clock_totp, ref_a.pub)  # clé d'origine
    assert old.status_code == 409
    r = client.post("/v1/referent/keys/rotate", json={"new_pub": "AAAA", "code": totp_code(ref_a.secret, clock_totp)}, headers=ref_a_headers)
    assert r.status_code == 422


def test_retire_only_after_cases_are_closed_and_never_the_current_key(client, ref_a, ref_a_headers, clock_totp):
    s1 = open_case(client, ref_a)
    _, r = _rotate(client, ref_a_headers, ref_a, clock_totp)
    old_id = client.get("/v1/referent/keys", headers=ref_a_headers).json()["items"][0]["id"]
    cur_id = r.json()["id"]
    code = lambda: totp_code(ref_a.secret, clock_totp)
    assert client.post(f"/v1/referent/keys/{cur_id}/retire", json={"code": code()}, headers=ref_a_headers).status_code == 409
    assert client.post(f"/v1/referent/keys/{old_id}/retire", json={"code": code()}, headers=ref_a_headers).status_code == 409  # dossier ouvert
    assert client.patch(f"/v1/referent/cases/{s1.case_id}/status", json={"status": "closed"}, headers=ref_a_headers).status_code == 200
    assert client.post(f"/v1/referent/keys/{old_id}/retire", json={"code": "123456"}, headers=ref_a_headers).status_code == 401
    r = client.post(f"/v1/referent/keys/{old_id}/retire", json={"code": code()}, headers=ref_a_headers)
    assert r.status_code == 200 and r.json()["retired_at"]
    assert client.post(f"/v1/referent/keys/{old_id}/retire", json={"code": code()}, headers=ref_a_headers).status_code == 409
    # une clé détruite ne peut plus être choisie par une nouvelle application
    bundle = client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": ref_a.join_code}).json()
    body = {"case_id": "00000000-0000-4000-8000-000000000001", "lookup_token": b64(secrets.token_bytes(32)),
            "client_pub": b64(secrets.token_bytes(32)), "referent_pub": b64(ref_a.pub),
            "envelope": seal(secrets.token_bytes(32), "00000000-0000-4000-8000-000000000001", "e2r", 0, b"x"),
            "pow": {"challenge": bundle["pow_challenge"], "counter": solve_pow(bundle["pow_challenge"], bundle["pow_bits"])}}
    assert client.post("/v1/public/cases", json=body, headers={"X-Join-Code": ref_a.join_code}).status_code == 409


def test_other_establishment_cannot_touch_my_keys(client, ref_a, ref_b, ref_a_headers, ref_b_headers, clock_totp):
    key_a = client.get("/v1/referent/keys", headers=ref_a_headers).json()["items"][0]["id"]
    _rotate(client, ref_a_headers, ref_a, clock_totp)
    r = client.post(f"/v1/referent/keys/{key_a}/retire", json={"code": totp_code(ref_b.secret, clock_totp)}, headers=ref_b_headers)
    assert r.status_code == 404
    assert [k["id"] for k in client.get("/v1/referent/keys", headers=ref_b_headers).json()["items"]] != [key_a]
    assert client.get("/v1/referent/keys").status_code in (401, 403)


def test_messages_to_a_case_whose_key_was_destroyed_are_refused(client, ref_a, ref_a_headers, clock_totp):
    s1 = open_case(client, ref_a)
    _rotate(client, ref_a_headers, ref_a, clock_totp)
    old_id = client.get("/v1/referent/keys", headers=ref_a_headers).json()["items"][0]["id"]
    client.patch(f"/v1/referent/cases/{s1.case_id}/status", json={"status": "in_review"}, headers=ref_a_headers)
    client.patch(f"/v1/referent/cases/{s1.case_id}/status", json={"status": "resolved"}, headers=ref_a_headers)
    r = client.post(f"/v1/referent/keys/{old_id}/retire", json={"code": totp_code(ref_a.secret, clock_totp)}, headers=ref_a_headers)
    assert r.status_code == 200
    msg = seal(s1.key, s1.case_id, "e2r", 1, b"encore")
    assert client.post(f"/v1/public/cases/{s1.case_id}/messages", json=msg, headers=s1.headers).status_code == 409
    rep = seal(s1.key, s1.case_id, "r2e", 1, b"reponse")
    assert client.post(f"/v1/referent/cases/{s1.case_id}/messages", json=rep, headers=ref_a_headers).status_code == 409
    # l'élève, lui, relit toujours son dossier (sa clé de dossier ne dépend pas de celle du référent)
    assert client.get(f"/v1/public/cases/{s1.case_id}/messages", headers=s1.headers).status_code == 200


def test_migration_backfills_pinned_key_for_existing_cases(client, ref_a, app, db):
    from sqlalchemy import select, text
    from app.db import migrate
    from app.models import Case, ReferentKey
    s = open_case(client, ref_a)
    db.execute(text("UPDATE cases SET referent_pub = NULL")); db.execute(text("DELETE FROM referent_keys")); db.commit()
    engine = db.get_bind()
    migrate(engine)
    db.expire_all()
    assert db.get(Case, s.case_id).referent_pub == ref_a.pub
    assert db.execute(select(ReferentKey)).scalars().one().pub == ref_a.pub
    migrate(engine)  # idempotent
    assert len(db.execute(select(ReferentKey)).scalars().all()) == 1
