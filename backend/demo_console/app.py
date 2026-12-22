"""Console de démonstration : joue le référent (Bloc 4 absent) et l'administrateur pour les essais complets.
Le chiffrement est fait ICI, avec la clé privée du référent de démonstration (volume /data/demo.json)."""
from __future__ import annotations

import json
import os
import threading
import time
from pathlib import Path

import httpx
import pyotp
from fastapi import FastAPI, HTTPException, Response
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, ConfigDict, Field

from . import referent_crypto as rc

API_URL = os.environ.get("API_URL", "http://api:8000")
DEMO_PATH = os.environ.get("DEMO_JSON", "/data/demo.json")
PAGE = (Path(__file__).parent / "page.html").read_text(encoding="utf-8")

app = FastAPI(title="Console de démonstration", docs_url=None, redoc_url=None, openapi_url=None)


def demo() -> dict:
    for _ in range(60):  # le serveur écrit le fichier au premier démarrage
        if os.path.exists(DEMO_PATH):
            return json.load(open(DEMO_PATH, encoding="utf-8"))
        time.sleep(1)
    raise HTTPException(503, "démo non initialisée")


class StaffSession:
    """Connexion du personnel (mot de passe + TOTP) avec renouvellement par refresh token."""

    def __init__(self, prefix: str, creds_key: str) -> None:
        self.prefix, self.creds_key = prefix, creds_key
        self.access = self.refresh = None
        self.lock = threading.Lock()
        self.http = httpx.Client(base_url=API_URL, timeout=20)

    def _login(self) -> None:
        creds = demo()[self.creds_key]
        r = self.http.post(f"/v1/{self.prefix}/auth/login", json={"email": creds["email"], "password": creds["password"]})
        r.raise_for_status()
        mfa = r.json()["mfa_token"]
        for attempt in range(3):  # chaque code TOTP ne sert qu'une fois : on attend le pas suivant si besoin
            code = pyotp.TOTP(creds["totp_secret"]).at(time.time() + 30 * attempt)
            m = self.http.post(f"/v1/{self.prefix}/auth/mfa", json={"mfa_token": mfa, "code": code})
            if m.status_code == 200:
                self.access, self.refresh = m.json()["access_token"], m.json()["refresh_token"]
                return
        raise HTTPException(502, "connexion au serveur refusée")

    def _renew(self) -> bool:
        if not self.refresh:
            return False
        r = self.http.post(f"/v1/{self.prefix}/auth/refresh", json={"refresh_token": self.refresh})
        if r.status_code != 200:
            return False
        self.access, self.refresh = r.json()["access_token"], r.json()["refresh_token"]
        return True

    def call(self, method: str, path: str, **kw) -> httpx.Response:
        with self.lock:
            if not self.access:
                self._login()
            for _ in range(2):
                r = self.http.request(method, f"/v1/{self.prefix}{path}", headers={"Authorization": f"Bearer {self.access}"}, **kw)
                if r.status_code != 401:
                    return r
                if not self._renew():
                    self._login()
            return r


referent = StaffSession("referent", "referent")
admin = StaffSession("admin", "admin")


def keys_for(case_id: str, client_pub_b64: str) -> tuple[bytes, bytes]:
    secret = rc.b64d(demo()["referent"]["secret_key"])
    return rc.session_keys(secret, rc.b64d(client_pub_b64), case_id)


def ok(r: httpx.Response) -> httpx.Response:
    if r.status_code >= 400:
        raise HTTPException(r.status_code, "erreur serveur")
    return r


def decode_message(e2r: bytes, r2e: bytes, case_id: str, env: dict, index: int) -> dict:
    base = {"seq": env["seq"], "direction": env["direction"], "at": env["created_at"]}
    try:
        key = e2r if env["direction"] == "e2r" else r2e
        payload = json.loads(rc.open_envelope(key, case_id, env, index))
    except (rc.VerificationError, ValueError, KeyError):
        return {**base, "kind": "unreadable"}
    if payload.get("t") == "text":
        return {**base, "kind": "text", "text": payload["body"]}
    if payload.get("t") == "file":
        return {**base, "kind": "file", "mime": payload["mime"], "size": payload["size"], "name": payload.get("name"),
                "blob": payload["blob"], "key": payload["key"]}
    return {**base, "kind": "unreadable"}


@app.get("/healthz")
def healthz():
    return {"status": "ok"}


@app.get("/", response_class=HTMLResponse)
def page():
    return PAGE


@app.get("/api/info")
def info():
    d = demo()
    return {"establishment": d["establishment_name"], "join_code": d["join_code"],
            "fingerprint": d["referent"]["fingerprint"], "referent_email": d["referent"]["email"],
            "admin_email": d["admin"]["email"]}


@app.get("/api/cases")
def cases():
    items = ok(referent.call("GET", "/cases", params={"limit": 100})).json()["items"]
    out = []
    for c in items:
        detail = ok(referent.call("GET", f"/cases/{c['case_id']}")).json()
        e2r, r2e = keys_for(c["case_id"], detail["client_pub"])
        msgs = [decode_message(e2r, r2e, c["case_id"], env, i) for i, env in enumerate(detail["envelopes"])]
        first = next((m for m in msgs if m["kind"] == "text"), None)
        out.append({**c, "preview": (first or {}).get("text", "(pièce jointe ou message illisible)")[:120],
                    "last_direction": msgs[-1]["direction"] if msgs else None})
    return sorted(out, key=lambda c: c["created_at"], reverse=True)


@app.get("/api/cases/{case_id}")
def case(case_id: str):
    detail = ok(referent.call("GET", f"/cases/{case_id}")).json()
    e2r, r2e = keys_for(case_id, detail["client_pub"])
    return {"case_id": case_id, "status": detail["status"],
            "messages": [decode_message(e2r, r2e, case_id, env, i) for i, env in enumerate(detail["envelopes"])]}


class Reply(BaseModel):
    model_config = ConfigDict(extra="forbid")
    text: str = Field(min_length=1, max_length=4000)


@app.post("/api/cases/{case_id}/reply")
def reply(case_id: str, body: Reply):
    detail = ok(referent.call("GET", f"/cases/{case_id}")).json()
    _, r2e = keys_for(case_id, detail["client_pub"])
    seq = len(detail["envelopes"])
    payload = json.dumps({"v": 1, "t": "text", "body": body.text}, ensure_ascii=False).encode()
    ok(referent.call("POST", f"/cases/{case_id}/messages", json=rc.seal_envelope(r2e, case_id, "r2e", seq, payload)))
    return {"ok": True}


class Status(BaseModel):
    model_config = ConfigDict(extra="forbid")
    status: str


@app.post("/api/cases/{case_id}/status")
def set_status(case_id: str, body: Status):
    return ok(referent.call("PATCH", f"/cases/{case_id}/status", json={"status": body.status})).json()


@app.get("/api/cases/{case_id}/blob/{blob_id}")
def blob(case_id: str, blob_id: str):
    data = case(case_id)
    file = next((m for m in data["messages"] if m.get("blob") == blob_id), None)
    if file is None:
        raise HTTPException(404)
    raw = ok(referent.call("GET", f"/cases/{case_id}/attachments/{blob_id}")).content
    try:
        clear = rc.open_attachment(rc.b64d(file["key"]), case_id, raw)
    except rc.VerificationError:
        raise HTTPException(422, "fichier non vérifiable")
    safe = file["mime"].split("/")[0] in ("image", "audio", "video")
    headers = {"X-Content-Type-Options": "nosniff", "Content-Security-Policy": "sandbox"}
    if not safe:
        name = "".join(ch for ch in (file.get("name") or "document") if ch.isalnum() or ch in "._- ") or "document"
        headers["Content-Disposition"] = f'attachment; filename="{name}"'
    return Response(clear, media_type=file["mime"] if safe else "application/octet-stream", headers=headers)


# --- Administration ------------------------------------------------------------------------------------

@app.get("/api/admin/overview")
def admin_overview():
    return {"establishments": ok(admin.call("GET", "/establishments")).json(),
            "stats": ok(admin.call("GET", "/stats")).json(),
            "audit": ok(admin.call("GET", "/audit", params={"limit": 30})).json()}


class NewEstablishment(BaseModel):
    model_config = ConfigDict(extra="forbid")
    name: str = Field(min_length=2, max_length=120)


@app.post("/api/admin/establishments")
def admin_create(body: NewEstablishment):
    return ok(admin.call("POST", "/establishments", json={"name": body.name})).json()


@app.post("/api/admin/establishments/{est_id}/rotate")
def admin_rotate(est_id: str):
    return ok(admin.call("POST", f"/establishments/{est_id}/join-code:rotate")).json()
