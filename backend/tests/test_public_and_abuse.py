import os
import uuid

import pytest
from fastapi.testclient import TestClient

from app.main import create_app
from app.db import make_engine
from conftest import b64, open_case, seal, solve_pow


def _bundle(client, ref):
    return client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": ref.join_code}).json()


def _create_body(client, ref, **over):
    b = _bundle(client, ref)
    cid = str(uuid.uuid4())
    key = os.urandom(32)
    body = {"case_id": cid, "lookup_token": b64(os.urandom(32)), "client_pub": b64(os.urandom(32)),
            "envelope": seal(key, cid, "e2r", 0, b"x"),
            "pow": {"challenge": b["pow_challenge"], "counter": solve_pow(b["pow_challenge"], b["pow_bits"])}}
    body.update(over)
    return body


def test_bundle_returns_referent_key_and_pow(client, ref_a):
    b = _bundle(client, ref_a)
    assert b["referent_pub"] == b64(ref_a.pub) and b["pow_bits"] == 8 and b["pow_challenge"]


@pytest.mark.parametrize("code", [None, "", "x", "ZZZZZZZZZZ", "' OR '1'='1", "../../etc/passwd", "A" * 200])
def test_bundle_bad_code_uniform_404(client, ref_a, code):
    h = {"X-Join-Code": code} if code is not None else {}
    assert client.get("/v1/public/establishments/bundle", headers=h).status_code == 404


def test_establishment_without_key_is_hidden(client, admin):
    est = client.post("/v1/admin/establishments", json={"name": "Sans clé"}, headers=admin).json()
    assert client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": est["join_code"]}).status_code == 404


def test_create_case_requires_valid_pow(client, ref_a):
    body = _create_body(client, ref_a)
    body["pow"]["counter"] += 1  # presque sûrement invalide
    from app import security
    import hashlib
    ch = body["pow"]["challenge"]
    while int.from_bytes(hashlib.sha256(f"{ch}:{body['pow']['counter']}".encode()).digest(), "big") >> 248 == 0:
        body["pow"]["counter"] += 1
    assert client.post("/v1/public/cases", json=body, headers={"X-Join-Code": ref_a.join_code}).status_code == 403


def test_pow_challenge_is_single_use(client, ref_a):
    body = _create_body(client, ref_a)
    h = {"X-Join-Code": ref_a.join_code}
    assert client.post("/v1/public/cases", json=body, headers=h).status_code == 201
    again = {**body, "case_id": str(uuid.uuid4())}
    again["envelope"] = seal(os.urandom(32), again["case_id"], "e2r", 0, b"x")
    assert client.post("/v1/public/cases", json=again, headers=h).status_code == 403


def test_forged_pow_challenge_rejected(client, ref_a):
    body = _create_body(client, ref_a)
    body["pow"] = {"challenge": "9999999999.deadbeef.0123456789abcdef0123", "counter": 1}
    assert client.post("/v1/public/cases", json=body, headers={"X-Join-Code": ref_a.join_code}).status_code == 403


def test_create_case_duplicate_id_conflict(client, ref_a):
    st = open_case(client, ref_a)
    body = _create_body(client, ref_a, case_id=st.case_id)
    body["envelope"] = seal(os.urandom(32), st.case_id, "e2r", 0, b"x")
    assert client.post("/v1/public/cases", json=body, headers={"X-Join-Code": ref_a.join_code}).status_code == 409


@pytest.mark.parametrize("mutate", [
    lambda b: b.update(case_id="1"),
    lambda b: b.update(case_id="'; DROP TABLE cases;--"),
    lambda b: b.update(lookup_token="court"),
    lambda b: b.update(client_pub="***" + "A" * 40),
    lambda b: b.update(admin=True),                       # mass assignment
    lambda b: b["envelope"].update(seq=1),
    lambda b: b["envelope"].update(direction="r2e"),
    lambda b: b["envelope"].update(version=2),
    lambda b: b["envelope"].update(nonce=b64(b"\x00" * 12)),
    lambda b: b["envelope"].update(ciphertext=b64(b"\x00" * 4)),
    lambda b: b["envelope"].update(extra="x"),
    lambda b: b.update(status="closed"),
])
def test_create_case_strict_validation(client, ref_a, mutate):
    body = _create_body(client, ref_a)
    mutate(body)
    r = client.post("/v1/public/cases", json=body, headers={"X-Join-Code": ref_a.join_code})
    assert r.status_code in (422, 403)
    assert "detail" not in r.json()  # pas de détail de validation exploitable


def test_json_too_large_rejected(client, ref_a):
    st = open_case(client, ref_a)
    big = b'{"x":"' + b"a" * 70_000 + b'"}'
    r = client.post(f"/v1/public/cases/{st.case_id}/messages", content=big,
                    headers={**st.headers, "Content-Type": "application/json"})
    assert r.status_code == 413


def test_blob_too_large_rejected_and_nothing_stored(client, ref_a, settings):
    small = settings.__class__(**{**settings.__dict__, "max_blob_bytes": 1000})
    app = create_app(small, make_engine("sqlite://"))
    assert app is not None  # configuration valide ; test réel ci-dessous sur l'app standard
    st = open_case(client, ref_a)
    client.app.state.settings = small
    r = client.post(f"/v1/public/cases/{st.case_id}/attachments", content=b"x" * 2000,
                    headers={**st.headers, "Content-Type": "application/octet-stream"})
    assert r.status_code == 413
    assert os.listdir(settings.blob_dir) == []


def test_case_quota(client, ref_a, settings):
    st = open_case(client, ref_a)
    client.app.state.settings = settings.__class__(**{**settings.__dict__, "case_quota_bytes": 1500})
    h = {**st.headers, "Content-Type": "application/octet-stream"}
    url = f"/v1/public/cases/{st.case_id}/attachments"
    assert client.post(url, content=b"x" * 1000, headers=h).status_code == 201
    assert client.post(url, content=b"x" * 1000, headers=h).status_code == 413
    assert len(os.listdir(settings.blob_dir)) == 1


@pytest.mark.parametrize("blob_id", ["../../etc/passwd", "..%2f..%2fsecret", "' OR 1=1--", "not-a-uuid", "0" * 36])
def test_blob_path_traversal_and_injection(client, ref_a, blob_id):
    st = open_case(client, ref_a)
    assert client.get(f"/v1/public/cases/{st.case_id}/attachments/{blob_id}", headers=st.headers).status_code == 404


@pytest.mark.parametrize("payload", ["' OR '1'='1", "1; DROP TABLE staff;--", "admin@x.org' --", "\" OR \"\"=\""])
def test_sql_injection_payloads_are_inert(client, ref_a, ref_a_headers, payload):
    r = client.post("/v1/referent/auth/login", json={"email": "a@b.cc", "password": payload})
    assert r.status_code == 401
    assert client.get("/v1/referent/cases", params={"status": payload}, headers=ref_a_headers).status_code == 422
    assert client.get(f"/v1/referent/cases/{payload}", headers=ref_a_headers).status_code == 404
    assert client.get("/v1/referent/cases", headers=ref_a_headers).status_code == 200  # tables intactes


def test_login_email_must_look_like_email(client):
    r = client.post("/v1/admin/auth/login", json={"email": "' OR 1=1 --", "password": "x"})
    assert r.status_code == 422


def test_rate_limit_case_creation(settings, clock_totp):
    s = settings.__class__(**{**settings.__dict__, "cases_per_hour_per_ip": 2})
    c = TestClient(create_app(s, make_engine("sqlite://")), raise_server_exceptions=False)
    codes = [c.post("/v1/public/cases", json={}, headers={"X-Join-Code": "ABCDEFGHJK"}).status_code for _ in range(4)]
    assert codes[:2] != [429, 429] and codes[2:] == [429, 429]


def test_rate_limit_case_auth(settings, clock_totp):
    s = settings.__class__(**{**settings.__dict__, "case_auth_per_min": 3})
    c = TestClient(create_app(s, make_engine("sqlite://")), raise_server_exceptions=False)
    cid = str(uuid.uuid4())
    codes = [c.get(f"/v1/public/cases/{cid}/messages", headers={"Authorization": "Case x.y"}).status_code
             for _ in range(5)]
    assert codes == [404, 404, 404, 429, 429]


def test_rate_limit_staff_login(settings, clock_totp):
    s = settings.__class__(**{**settings.__dict__, "staff_login_per_min_per_ip": 3})
    c = TestClient(create_app(s, make_engine("sqlite://")), raise_server_exceptions=False)
    codes = [c.post("/v1/admin/auth/login", json={"email": "a@b.cc", "password": "x"}).status_code for _ in range(5)]
    assert codes[-1] == 429


def test_security_headers_and_no_server_banner(client):
    r = client.get("/healthz")
    h = {k.lower(): v for k, v in r.headers.items()}
    assert h["x-content-type-options"] == "nosniff" and h["cache-control"] == "no-store"
    assert h["referrer-policy"] == "no-referrer" and "default-src 'none'" in h["content-security-policy"]
    assert "strict-transport-security" in h and "x-request-id" in h
    assert "server" not in h and "x-powered-by" not in h
    assert "access-control-allow-origin" not in h


def test_docs_disabled_by_default(client):
    for path in ("/docs", "/openapi.json", "/redoc"):
        assert client.get(path).status_code == 404


def test_errors_are_problem_json_without_leak(client, ref_a):
    r = client.get("/v1/referent/cases")
    assert r.headers["content-type"].startswith("application/problem+json")
    assert set(r.json()) == {"type", "title", "status", "request_id"}
    assert client.get("/v1/inexistant").status_code == 404
    assert client.put("/v1/public/cases").status_code == 405


def test_unexpected_error_is_closed_and_generic(app, client, ref_a, monkeypatch):
    from app.routers import public

    def boom(*a, **k):
        raise RuntimeError("secret interne /chemin/disque mot-de-passe")

    monkeypatch.setattr(public, "_establishment_by_code", boom)
    r = client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": ref_a.join_code})
    assert r.status_code == 500
    assert "secret" not in r.text and "RuntimeError" not in r.text


def test_config_fails_closed():
    from app.config import ConfigError, Settings
    with pytest.raises(ConfigError):
        Settings(database_url="sqlite://", blob_dir="b", referent_jwt_secret="court", admin_jwt_secret="x" * 40,
                 server_secret="s" * 40)
    with pytest.raises(ConfigError):
        Settings(database_url="sqlite://", blob_dir="b", referent_jwt_secret="x" * 40, admin_jwt_secret="x" * 40,
                 server_secret="s" * 40)
    os.environ.pop("SENTINELLE_SERVER_SECRET", None)
    with pytest.raises(ConfigError):
        Settings.from_env()
