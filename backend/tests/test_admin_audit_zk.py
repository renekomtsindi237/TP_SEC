import json
import os

from sqlalchemy import select, text

from conftest import open_case, seal


def test_establishment_lifecycle(client, admin):
    r = client.post("/v1/admin/establishments", json={"name": "Lycée Test"}, headers=admin)
    assert r.status_code == 201
    est = r.json()
    assert len(est["join_code"].split("-")) == 4 and est["has_referent_key"] is False
    listing = client.get("/v1/admin/establishments", headers=admin).json()
    assert [e["name"] for e in listing] == ["Lycée Test"]
    assert "join_code" not in listing[0]  # le code n'est montré qu'à la création
    r = client.patch(f"/v1/admin/establishments/{est['id']}", json={"name": "Lycée Renommé", "active": False}, headers=admin)
    assert r.json()["name"] == "Lycée Renommé" and r.json()["active"] is False


def test_admin_input_validation(client, admin):
    assert client.post("/v1/admin/establishments", json={"name": "x"}, headers=admin).status_code == 422
    assert client.post("/v1/admin/establishments", json={"name": "Ok ok", "role": "admin"}, headers=admin).status_code == 422
    assert client.patch("/v1/admin/establishments/pas-un-uuid", json={"active": True}, headers=admin).status_code == 404
    assert client.post("/v1/admin/referents/pas-un-uuid:revoke", headers=admin).status_code == 404


def test_rotating_join_code_invalidates_old_one(client, admin, ref_a):
    old = ref_a.join_code
    assert client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": old}).status_code == 200
    new = client.post(f"/v1/admin/establishments/{ref_a.est_id}/join-code:rotate", headers=admin).json()["join_code"]
    assert new != old
    assert client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": old}).status_code == 404
    assert client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": new}).status_code == 200


def test_deactivated_establishment_refuses_new_cases(client, admin, ref_a):
    client.patch(f"/v1/admin/establishments/{ref_a.est_id}", json={"active": False}, headers=admin)
    assert client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": ref_a.join_code}).status_code == 404


def test_stats_are_aggregates_only(client, admin, ref_a, ref_b):
    s1 = open_case(client, ref_a)
    open_case(client, ref_a)
    open_case(client, ref_b)
    stats = client.get("/v1/admin/stats", headers=admin).json()
    assert stats["cases_by_status"] == {"new": 3}
    assert sum(stats["cases_by_week"].values()) == 3
    assert s1.case_id not in json.dumps(stats)


def test_admin_responses_never_expose_content_fields(client, admin, ref_a):
    st = open_case(client, ref_a)
    forbidden = {"envelope", "envelopes", "ciphertext", "nonce", "client_pub", "lookup_token", "blob", "blobs",
                 "referent_pub", "case_id"}
    for path in ("/v1/admin/establishments", "/v1/admin/stats", "/v1/admin/audit"):
        body = client.get(path, headers=admin).text
        for key in forbidden:
            assert f'"{key}"' not in body, (path, key)
        assert st.case_id not in body
    # le schéma d'API lui-même ne déclare aucun champ de contenu pour l'admin
    from app.main import create_app  # noqa: F401
    from app import schemas
    for model in (schemas.EstablishmentOut, schemas.StatsOut, schemas.AuditOut, schemas.AuditEntryOut,
                  schemas.InviteOut, schemas.JoinCodeOut):
        assert forbidden.isdisjoint(model.model_fields), model


def test_audit_trail_covers_staff_actions_without_content(client, admin, ref_a, ref_a_headers):
    st = open_case(client, ref_a, b"CONTENU-TRES-SECRET")
    client.get(f"/v1/referent/cases/{st.case_id}", headers=ref_a_headers)
    client.patch(f"/v1/referent/cases/{st.case_id}/status", json={"status": "in_review"}, headers=ref_a_headers)
    audit = client.get("/v1/admin/audit", headers=admin).json()
    actions = [i["action"] for i in audit["items"]]
    for expected in ("etablissement.creation", "referent.invitation", "compte.active", "login.ok",
                     "dossier.lecture", "dossier.statut:new>in_review"):
        assert expected in actions, expected
    assert audit["chain_valid"] is True
    assert "CONTENU-TRES-SECRET" not in json.dumps(audit)


def test_audit_chain_detects_tampering(client, admin, ref_a, db):
    assert client.get("/v1/admin/audit", headers=admin).json()["chain_valid"] is True
    db.execute(text("UPDATE audit_log SET action='etablissement.suppression' WHERE id=1"))
    db.commit()
    assert client.get("/v1/admin/audit", headers=admin).json()["chain_valid"] is False


def test_audit_failure_cancels_action(client, admin, monkeypatch, db):
    """Pas d'action du personnel sans trace : si l'audit échoue, l'établissement n'est pas créé."""
    from app.routers import admin as admin_router

    def broken(*a, **k):
        raise RuntimeError("disque plein")

    monkeypatch.setattr(admin_router.audit, "record", broken)
    r = client.post("/v1/admin/establishments", json={"name": "Fantôme"}, headers=admin)
    assert r.status_code == 500
    monkeypatch.undo()
    assert client.get("/v1/admin/establishments", headers=admin).json() == []


def test_audit_pagination(client, admin, ref_a):
    first = client.get("/v1/admin/audit?limit=2", headers=admin).json()
    assert len(first["items"]) == 2 and first["next_cursor"]
    second = client.get(f"/v1/admin/audit?limit=2&cursor={first['next_cursor']}", headers=admin).json()
    assert {i["id"] for i in first["items"]}.isdisjoint({i["id"] for i in second["items"]})


def test_server_never_sees_plaintext(client, ref_a, ref_a_headers, app, settings):
    """Zero-knowledge : le marqueur clair n'existe ni en base, ni dans les fichiers, ni dans les réponses."""
    marker = b"MARQUEUR-CLAIR-SECRET-9137"
    st = open_case(client, ref_a, marker)
    attach = os.urandom(300) + b"x" * 0
    h = {**st.headers, "Content-Type": "application/octet-stream"}
    from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
    sealed_file = ChaCha20Poly1305(st.key).encrypt(b"\x00" * 12, marker + attach, b"")
    client.post(f"/v1/public/cases/{st.case_id}/attachments", content=sealed_file, headers=h)
    conn = app.state.session_factory().connection().connection
    dump = "\n".join(conn.iterdump()).encode()
    assert marker not in dump
    for name in os.listdir(settings.blob_dir):
        assert marker not in open(os.path.join(settings.blob_dir, name), "rb").read()
    body = client.get(f"/v1/referent/cases/{st.case_id}", headers=ref_a_headers).content
    assert marker not in body
    # le référent, lui, peut ouvrir (le serveur n'est qu'un transporteur)
    env = json.loads(body)["envelopes"][0]
    import base64
    pad = lambda s: s + "=" * (-len(s) % 4)
    nonce = base64.urlsafe_b64decode(pad(env["nonce"]))
    ct = base64.urlsafe_b64decode(pad(env["ciphertext"]))
    aad = f"1|{st.case_id}|e2r|0".encode()
    assert ChaCha20Poly1305(st.key).decrypt(nonce[:12], ct, aad) == marker


def test_no_sensitive_data_in_logs(client, ref_a, caplog):
    import logging
    caplog.set_level(logging.DEBUG)
    st = open_case(client, ref_a)
    client.get(f"/v1/public/cases/{st.case_id}/messages", headers=st.headers)
    text_logs = caplog.text
    from conftest import b64
    assert b64(st.token) not in text_logs and ref_a.join_code not in text_logs


def test_stats_expose_security_alerts_counters_only(client, admin, ref_a):
    for _ in range(3):
        client.post("/v1/referent/auth/login", json={"email": ref_a.email, "password": "faux-mot-de-passe-1"})
    stats = client.get("/v1/admin/stats", headers=admin).json()
    assert stats["alerts_24h"]["login.echec"] == 3
    assert set(stats["alerts_24h"]) == {"login.echec", "mfa.echec", "refresh.reutilisation"}
    assert ref_a.email not in json.dumps(stats)  # des compteurs, jamais d'identité
