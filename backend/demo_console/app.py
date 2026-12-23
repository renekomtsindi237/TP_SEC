"""Serveur web de l'environnement de démonstration.

- Sert l'espace du référent (dossier `referent/`, Bloc 4) : pages statiques seulement. Le déchiffrement se fait dans
  le navigateur ; ce serveur ne détient AUCUNE clé du référent.
- Relaie `/v1/referent/*` vers l'API (même origine : pas de CORS) et rien d'autre.
- Console d'administration `/admin` : l'administrateur de démonstration ne voit que des métadonnées.
- `/demo/*` (compte et clé de test) n'existe que si DEMO_MODE=1."""
from __future__ import annotations

import json
import os
import threading
import time
from pathlib import Path

import httpx
import pyotp
from fastapi import FastAPI, HTTPException, Request, Response
from fastapi.responses import FileResponse, JSONResponse
from pydantic import BaseModel, ConfigDict, Field

API_URL = os.environ.get("API_URL", "http://api:8000")
DEMO_PATH = os.environ.get("DEMO_JSON", "/data/demo.json")
DEMO_MODE = os.environ.get("DEMO_MODE", "1") == "1"
_here = Path(__file__).resolve().parent
WEB = Path(os.environ.get("REFERENT_DIR") or next((d for d in (_here.parent / "referent", _here.parent.parent / "referent") if d.is_dir()),
                                                  _here.parent / "referent")).resolve()
ADMIN = Path(__file__).parent / "admin"

CSP = ("default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; img-src 'self' blob:; "
       "media-src blob:; connect-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'; object-src 'none'")
HEADERS = {"Content-Security-Policy": CSP, "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer",
           "X-Frame-Options": "DENY", "Cache-Control": "no-store", "Cross-Origin-Opener-Policy": "same-origin",
           "Permissions-Policy": "camera=(), microphone=(), geolocation=()"}

app = FastAPI(title="Espace référent", docs_url=None, redoc_url=None, openapi_url=None)


@app.middleware("http")
async def secure_headers(request: Request, call_next):
    response = await call_next(request)
    for k, v in HEADERS.items():
        response.headers.setdefault(k, v)
    return response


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



admin = StaffSession("admin", "admin")


def ok(r: httpx.Response) -> httpx.Response:
    if r.status_code >= 400:
        raise HTTPException(r.status_code, "erreur serveur")
    return r


@app.get("/favicon.ico", include_in_schema=False)
def favicon():
    return Response(status_code=204)


@app.get("/healthz")
def healthz():
    return {"status": "ok"}


# --- Espace du référent : fichiers statiques ----------------------------------------------------------------

STATIC = {"/": "index.html", "/style.css": "style.css", "/js/app.js": "js/app.js", "/js/crypto.js": "js/crypto.js",
          "/vendor/sodium.bundle.js": "vendor/sodium.bundle.js", "/img/logo.svg": "img/logo.svg"}
TYPES = {".svg": "image/svg+xml", ".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8", ".js": "text/javascript; charset=utf-8"}


def _static(path: str) -> Response:
    file = WEB / STATIC[path]
    return FileResponse(file, media_type=TYPES[file.suffix])


for _p in STATIC:
    app.add_api_route(_p, (lambda p=_p: _static(p)), methods=["GET"], include_in_schema=False)


# --- Relais vers l'API, surface référent uniquement ----------------------------------------------------------

_relay = httpx.AsyncClient(base_url=API_URL, timeout=30)


@app.api_route("/v1/referent/{path:path}", methods=["GET", "POST", "PATCH"])
async def relay(path: str, request: Request):
    if ".." in path or "//" in path:
        raise HTTPException(404)
    headers = {k: v for k, v in request.headers.items() if k.lower() in ("authorization", "content-type")}
    r = await _relay.request(request.method, f"/v1/referent/{path}", params=request.query_params,
                             content=await request.body(), headers=headers)
    keep = {k: v for k, v in r.headers.items() if k.lower() in ("content-type", "retry-after")}
    return Response(r.content, status_code=r.status_code, headers=keep)


# --- Démonstration seulement : compte et clé de test ---------------------------------------------------------

_last_step = [0]
_lock = threading.Lock()


@app.get("/demo/info")
def demo_info():
    if not DEMO_MODE:
        return {"demo": False}
    d = demo()
    return {"demo": True, "establishment": d["establishment_name"], "join_code": d["join_code"]}


@app.get("/demo/credentials")
def demo_credentials():
    if not DEMO_MODE:
        raise HTTPException(404)
    r = demo()["referent"]
    return {"email": r["email"], "password": r["password"], "secret_key": r["secret_key"], "fingerprint": r["fingerprint"]}


@app.get("/demo/totp")
def demo_totp():
    if not DEMO_MODE:
        raise HTTPException(404)
    with _lock:
        step = int(time.time() // 30)
        if step <= _last_step[0]:
            step = _last_step[0] + 1  # un code ne sert qu'une fois : on prend celui du pas suivant
        _last_step[0] = step
        return {"code": pyotp.TOTP(demo()["referent"]["totp_secret"]).at(step * 30)}


# --- Administration : métadonnées seulement -------------------------------------------------------------------

@app.get("/admin")
def admin_page():
    return FileResponse(ADMIN / "index.html", media_type=TYPES[".html"])


@app.get("/admin/admin.js")
def admin_js():
    return FileResponse(ADMIN / "admin.js", media_type=TYPES[".js"])


@app.get("/api/admin/overview")
def admin_overview():
    return {"establishments": ok(admin.call("GET", "/establishments")).json(),
            "stats": ok(admin.call("GET", "/stats")).json(),
            "audit": ok(admin.call("GET", "/audit", params={"limit": 40})).json()}


class NewEstablishment(BaseModel):
    model_config = ConfigDict(extra="forbid")
    name: str = Field(min_length=2, max_length=120)


@app.post("/api/admin/establishments")
def admin_create(body: NewEstablishment):
    return ok(admin.call("POST", "/establishments", json={"name": body.name})).json()


@app.post("/api/admin/establishments/{est_id}/rotate")
def admin_rotate(est_id: str):
    return ok(admin.call("POST", f"/establishments/{est_id}/join-code:rotate")).json()


class Invite(BaseModel):
    model_config = ConfigDict(extra="forbid")
    email: str = Field(min_length=5, max_length=254)


@app.post("/api/admin/establishments/{est_id}/invite")
def admin_invite(est_id: str, body: Invite):
    return ok(admin.call("POST", f"/establishments/{est_id}/referents:invite", json={"email": body.email})).json()
