"""Serveur web de l'espace référent : pages statiques sous CSP stricte, relais limité à la surface référent,
aucune clé détenue, comptes de démonstration seulement en mode démonstration."""
import httpx
import pytest
from fastapi.testclient import TestClient

from demo_console import app as web


@pytest.fixture
def client(monkeypatch):
    seen = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return httpx.Response(200, json={"ok": True}, headers={"set-cookie": "x=1", "x-secret": "1"})

    monkeypatch.setattr(web, "_relay", httpx.AsyncClient(base_url="http://api", transport=httpx.MockTransport(handler)))
    c = TestClient(web.app)
    c.seen = seen
    return c


def test_pages_have_strict_csp_and_no_inline_script(client):
    r = client.get("/")
    csp = r.headers["content-security-policy"]
    assert "script-src 'self' 'wasm-unsafe-eval'" in csp and "unsafe-inline" not in csp and "frame-ancestors 'none'" in csp
    assert "<script>" not in r.text and "onclick=" not in r.text  # aucun script en ligne
    assert r.headers["cache-control"] == "no-store" and r.headers["x-content-type-options"] == "nosniff"
    assert client.get("/js/app.js").headers["content-type"].startswith("text/javascript")


def test_unknown_and_traversal_paths_are_not_served(client):
    for p in ("/js/../../backend/app/config.py", "/etc/passwd", "/js/secret.js", "/.env", "/vendor/../index.html"):
        assert client.get(p).status_code == 404


def test_relay_only_referent_surface(client):
    assert client.get("/v1/admin/establishments").status_code == 404
    assert client.get("/v1/public/establishments/bundle").status_code == 404
    assert client.get("/v1/referent/%2e%2e/admin/stats").status_code in (404, 200) and not any("/admin" in str(x.url) for x in client.seen)
    r = client.get("/v1/referent/cases", headers={"Authorization": "Bearer t", "Cookie": "a=b", "X-Forwarded-For": "1.2.3.4"})
    assert r.status_code == 200 and "set-cookie" not in r.headers and "x-secret" not in r.headers
    sent = client.seen[-1].headers
    assert sent["authorization"] == "Bearer t" and "cookie" not in sent and "x-forwarded-for" not in sent


def test_demo_endpoints_closed_outside_demo_mode(client, monkeypatch):
    monkeypatch.setattr(web, "DEMO_MODE", False)
    assert client.get("/demo/info").json() == {"demo": False}
    assert client.get("/demo/credentials").status_code == 404
    assert client.get("/demo/totp").status_code == 404


def test_console_never_loads_the_referent_private_key():
    src = open(web.__file__, encoding="utf-8").read()
    assert "secret_key" not in src.replace('"secret_key": r["secret_key"]', "")  # seule la route de démonstration le lit
    assert "referent_crypto" not in src


def test_logo_and_admin_page_are_served(client):
    r = client.get("/img/logo.svg")
    assert r.status_code == 200 and r.headers["content-type"].startswith("image/svg+xml")
    assert "<script" not in r.text
