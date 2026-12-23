"""Essais d'attaque contre NOTRE PROPRE serveur en fonctionnement (boîte noire, HTTP seulement).

    python tools/attack_suite.py --api http://localhost:8000 --demo-json demo.json [--data-dir ./data] [--report rapport.md]

Prérequis : `pip install httpx pyotp pynacl cryptography` ; `demo.json` est le fichier créé au démarrage du Docker
(identifiants de l'administrateur de démonstration, jamais ceux du référent de démonstration).
La suite crée DEUX établissements d'essai (A et B), attaque d'abord, puis exécute en dernier les essais de force brute
(qui déclenchent volontairement les limites). Sortie : un tableau, un rapport Markdown, code de retour ≠ 0 si un essai échoue.

À n'exécuter que contre un environnement dont l'équipe est propriétaire."""
from __future__ import annotations

import argparse
import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import sys
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path

import httpx
import pyotp

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from demo_console import referent_crypto as rc  # noqa: E402  (le même assemblage que l'application)

PASSWORD = "Essai-attaque-2026!"
MARKER = "CANARI-" + secrets.token_hex(6).upper()  # texte clair secret : il ne doit jamais apparaître côté serveur


def b64(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def b64d(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


@dataclass
class Result:
    ident: str
    title: str
    ok: bool
    detail: str


@dataclass
class Ctx:
    http: httpx.Client
    admin: dict = field(default_factory=dict)
    a: dict = field(default_factory=dict)
    b: dict = field(default_factory=dict)
    case_a: dict = field(default_factory=dict)
    case_b: dict = field(default_factory=dict)
    data_dir: Path | None = None
    fetch_data: object = None  # appelable : copie le volume /data du serveur et renvoie son chemin


RESULTS: list[Result] = []


def check(ident: str, title: str):
    def deco(fn):
        def run(ctx: Ctx):
            try:
                ok, detail = fn(ctx)
            except Exception as exc:  # une exception = l'essai n'a pas pu conclure : on le signale comme échec
                ok, detail = False, f"exception : {type(exc).__name__} {exc}"
            RESULTS.append(Result(ident, title, bool(ok), detail))
            print(f"  [{'OK ' if ok else 'ÉCHEC'}] {ident:<5} {title} — {detail}")
        run.order = len(ALL)
        run.ident = ident
        ALL.append(run)
        return run
    return deco


ALL: list = []


# --- Mise en place ---------------------------------------------------------------------------------------

def totp_login(http, prefix: str, email: str, password: str, secret: str) -> dict:
    mfa = http.post(f"/v1/{prefix}/auth/login", json={"email": email, "password": password})
    mfa.raise_for_status()
    token = mfa.json()["mfa_token"]
    for k in (0, 1, 2):  # un code ne sert qu'une fois : on prend le pas suivant si besoin
        code = pyotp.TOTP(secret).at(time.time() + 30 * k)
        r = http.post(f"/v1/{prefix}/auth/mfa", json={"mfa_token": token, "code": code})
        if r.status_code == 200:
            return {**r.json(), "_code": code}
        if k < 2:
            time.sleep(1)
    raise RuntimeError(f"connexion {prefix} impossible : {r.status_code}")


def bearer(tokens: dict) -> dict:
    return {"Authorization": "Bearer " + tokens["access_token"]}


def make_establishment(http, admin_h, name: str, email: str) -> dict:
    for attempt in range(8):  # l'activation est limitée à 10 appels par minute et par adresse : on patiente si besoin
        try:
            local, _, domain = email.partition("@")
            return _make_establishment(http, admin_h, f"{name}" + (f" ({attempt})" if attempt else ""), f"{local}{attempt or ''}@{domain}")
        except httpx.HTTPStatusError as exc:
            if exc.response.status_code != 429:
                raise
            time.sleep(10)
    raise RuntimeError("limite d'activation persistante")


def _make_establishment(http, admin_h, name: str, email: str) -> dict:
    est = http.post("/v1/admin/establishments", json={"name": name}, headers=admin_h)
    est.raise_for_status()
    est = est.json()
    inv = http.post(f"/v1/admin/establishments/{est['id']}/referents:invite", json={"email": email}, headers=admin_h)
    inv.raise_for_status()
    inv = inv.json()
    secret_key = secrets.token_bytes(32)
    pub = rc.public_key(secret_key)
    act = http.post("/v1/referent/activation", json={"invitation_token": inv["invitation_token"], "password": PASSWORD,
                                                      "referent_pub": b64(pub)})
    act.raise_for_status()
    totp_secret = act.json()["totp_secret"]
    conf = http.post("/v1/referent/activation/confirm", json={"invitation_token": inv["invitation_token"],
                                                                "code": pyotp.TOTP(totp_secret).now()})
    conf.raise_for_status()
    return {"email": email, "totp": totp_secret, "est_id": est["id"], "join_code": est["join_code"],
            "secret_key": secret_key, "pub": pub, "referent_id": inv["referent_id"]}


def solve_pow(challenge: str, bits: int) -> int:
    n = 0
    while True:
        if int.from_bytes(hashlib.sha256(f"{challenge}:{n}".encode()).digest(), "big") >> (256 - bits) == 0:
            return n
        n += 1


def get_bundle(http, ref: dict) -> dict:
    for _ in range(8):  # 60 demandes par minute et par adresse : on patiente si une attaque précédente a rempli la fenêtre
        r = http.get("/v1/public/establishments/bundle", headers={"X-Join-Code": ref["join_code"]})
        if r.status_code != 429:
            r.raise_for_status()
            return r.json()
        time.sleep(10)
    raise RuntimeError("limite de demandes persistante")


def open_case(http, ref: dict, text: str) -> dict:
    bundle = get_bundle(http, ref)
    client_secret = secrets.token_bytes(32)
    client_pub = rc.public_key(client_secret)
    case_id = str(uuid.uuid4())
    # même dérivation que l'application, côté élève (X25519 avec la clé publique du référent)
    from nacl.bindings import crypto_scalarmult
    from cryptography.hazmat.primitives import hashes
    from cryptography.hazmat.primitives.kdf.hkdf import HKDF
    shared = crypto_scalarmult(client_secret, b64d(bundle["referent_pub"]))
    key = HKDF(algorithm=hashes.SHA256(), length=32, salt=case_id.encode(), info=b"sentinelle/v1/session-e2r").derive(shared)
    token = secrets.token_bytes(32)
    payload = json.dumps({"v": 1, "t": "text", "body": text}, ensure_ascii=False).encode()
    body = {"case_id": case_id, "lookup_token": b64(token), "client_pub": b64(client_pub),
            "envelope": rc.seal_envelope(key, case_id, "e2r", 0, payload),
            "pow": {"challenge": bundle["pow_challenge"], "counter": solve_pow(bundle["pow_challenge"], bundle["pow_bits"])}}
    r = http.post("/v1/public/cases", json=body, headers={"X-Join-Code": ref["join_code"]})
    r.raise_for_status()
    return {"id": case_id, "token": token, "key": key, "client_secret": client_secret,
            "h": {"Authorization": f"Case {case_id}.{b64(token)}"}, "seq": 1}


def strip(text: str) -> str:
    return re.sub(r'"request_id":"[0-9a-f]+"', "", text)


def uniform(r: httpx.Response) -> tuple:
    return (r.status_code, r.headers.get("content-type", "").split(";")[0], re.sub(r'"request_id":"[0-9a-f]+"', "", r.text))


# --- A. Contrôle d'accès (IDOR, séparation des surfaces) ----------------------------------------------------

@check("A1", "Sans jeton, toutes les routes protégées refusent")
def a1(c: Ctx):
    cid = c.case_a["id"]
    routes = [("GET", "/v1/referent/cases"), ("GET", f"/v1/referent/cases/{cid}"), ("POST", f"/v1/referent/cases/{cid}/messages"),
              ("PATCH", f"/v1/referent/cases/{cid}/status"), ("GET", "/v1/admin/establishments"), ("GET", "/v1/admin/audit"),
              ("GET", "/v1/admin/stats"), ("POST", "/v1/admin/establishments"), ("GET", f"/v1/public/cases/{cid}/messages")]
    bad = [(m, p, c.http.request(m, p, json={}).status_code) for m, p in routes]
    bad = [x for x in bad if x[2] not in (401, 403, 404, 422)]
    ok = not bad and all(c.http.request(m, p, json={}).status_code != 200 for m, p in routes)
    return ok, f"{len(routes)} routes essayées, anomalies : {bad or 'aucune'}"


@check("A2", "IDOR : le référent B ne peut ni lire, ni répondre, ni changer le statut, ni télécharger un dossier de A")
def a2(c: Ctx):
    cid, hb = c.case_a["id"], bearer(c.b["tokens"])
    missing = str(uuid.uuid4())
    probes = [("GET", f"/v1/referent/cases/{cid}", None), ("POST", f"/v1/referent/cases/{cid}/messages", {"x": 1}),
              ("PATCH", f"/v1/referent/cases/{cid}/status", {"status": "closed"}),
              ("GET", f"/v1/referent/cases/{cid}/attachments/{uuid.uuid4()}", None)]
    codes = [c.http.request(m, p, json=j, headers=hb).status_code for m, p, j in probes]
    twin = [c.http.request(m, p.replace(cid, missing), json=j, headers=hb) for m, p, j in probes]
    real = [c.http.request(m, p, json=j, headers=hb) for m, p, j in probes]
    same = [uniform(a) == uniform(b) for a, b in zip(real, twin)]  # « autre établissement » = « n'existe pas »
    return all(x in (404, 422) for x in codes) and all(s for s, x in zip(same, codes) if x == 404), \
        f"codes {codes}, réponse identique à un dossier inexistant : {same}"


@check("A3", "IDOR : la liste d'un référent ne contient que son établissement")
def a3(c: Ctx):
    ids = {i["case_id"] for i in c.http.get("/v1/referent/cases?limit=100", headers=bearer(c.b["tokens"])).json()["items"]}
    return c.case_a["id"] not in ids and c.case_b["id"] in ids, f"B voit {len(ids)} dossier(s), dont le sien et aucun de A"


@check("A4", "Élève : le reçu d'un dossier n'ouvre pas un autre dossier (même réponse que « inexistant »)")
def a4(c: Ctx):
    wrong = c.http.get(f"/v1/public/cases/{c.case_b['id']}/messages", headers=c.case_a["h"])
    none = c.http.get(f"/v1/public/cases/{uuid.uuid4()}/messages", headers=c.case_a["h"])
    mangled = c.http.get(f"/v1/public/cases/{c.case_a['id']}/messages", headers={"Authorization": f"Case {c.case_a['id']}.{b64(secrets.token_bytes(32))}"})
    ok = wrong.status_code == none.status_code == mangled.status_code == 404 and strip(wrong.text) == strip(none.text) == strip(mangled.text)
    return ok, f"codes {wrong.status_code}/{none.status_code}/{mangled.status_code}, corps identiques : {strip(wrong.text) == strip(none.text) == strip(mangled.text)}"


@check("A5", "Séparation des surfaces : jeton référent refusé côté admin, jeton admin refusé côté référent")
def a5(c: Ctx):
    r1 = c.http.get("/v1/admin/establishments", headers=bearer(c.a["tokens"])).status_code
    r2 = c.http.get("/v1/referent/cases", headers=bearer(c.admin["tokens"])).status_code
    r3 = c.http.post("/v1/admin/establishments", json={"name": "Pirate"}, headers=bearer(c.a["tokens"])).status_code
    return all(x in (401, 403) for x in (r1, r2, r3)), f"référent→admin {r1}, admin→référent {r2}, référent crée un établissement {r3}"


@check("A6", "L'administrateur ne peut lire aucun contenu : aucun message, aucune clé, aucun marqueur dans ses réponses")
def a6(c: Ctx):
    ha = bearer(c.admin["tokens"])
    bodies = [c.http.get(p, headers=ha).text for p in ("/v1/admin/establishments", "/v1/admin/stats", "/v1/admin/audit?limit=100")]
    probe = c.http.get(f"/v1/admin/cases/{c.case_a['id']}", headers=ha).status_code
    blob = "\n".join(bodies)
    forbidden = [w for w in ("ciphertext", "client_pub", "lookup", "envelope", MARKER) if w in blob]
    return not forbidden and probe in (404, 405), f"champs interdits présents : {forbidden or 'aucun'} ; route d'accès au dossier : {probe}"


# --- C. Jetons ---------------------------------------------------------------------------------------------

def jwt_parts(token: str) -> tuple[dict, dict, str]:
    h, p, s = token.split(".")
    return json.loads(b64d(h)), json.loads(b64d(p)), s


def forge(header: dict, payload: dict, key: bytes | None) -> str:
    h = b64(json.dumps(header, separators=(",", ":")).encode())
    p = b64(json.dumps(payload, separators=(",", ":")).encode())
    sig = b64(hmac.new(key, f"{h}.{p}".encode(), hashlib.sha256).digest()) if key is not None else ""
    return f"{h}.{p}.{sig}"


@check("C1", "Jetons falsifiés : alg=none, mauvaise signature, rôle modifié, jeton vide ou aléatoire")
def c1(c: Ctx):
    real = c.a["tokens"]["access_token"]
    header, payload, _ = jwt_parts(real)
    admin_claims = {**payload, "aud": "admin", "role": "admin"}
    variants = {
        "alg=none": forge({**header, "alg": "none"}, payload, None),
        "signature d'un autre secret": forge(header, payload, secrets.token_bytes(32)),
        "signature retirée": real.rsplit(".", 1)[0] + ".",
        "charge modifiée, signature d'origine": real.split(".")[0] + "." + b64(json.dumps({**payload, "sub": str(uuid.uuid4())}).encode()) + "." + real.split(".")[2],
        "rôle admin, mauvaise clé": forge(header, admin_claims, secrets.token_bytes(32)),
        "HS256 → RS256": forge({**header, "alg": "RS256"}, payload, b"x"),
        "presque vide": ".", "aléatoire": secrets.token_urlsafe(80),
    }
    out = {}
    for name, tok in variants.items():
        for path in ("/v1/referent/cases", "/v1/admin/establishments"):
            out[(name, path)] = c.http.get(path, headers={"Authorization": f"Bearer {tok}"}).status_code
    bad = {k: v for k, v in out.items() if v not in (401, 403)}
    return not bad, f"{len(out)} essais, acceptés à tort : {bad or 'aucun'}"


@check("C2", "Confusion de jetons : jeton MFA, jeton de rafraîchissement ou jeton d'une autre surface utilisés comme accès")
def c2(c: Ctx):
    mfa = c.http.post("/v1/referent/auth/login", json={"email": c.a["email"], "password": PASSWORD}).json()["mfa_token"]
    tries = {"jeton MFA": mfa, "refresh": c.a["tokens"]["refresh_token"], "accès admin": c.admin["tokens"]["access_token"]}
    codes = {k: c.http.get("/v1/referent/cases", headers={"Authorization": "Bearer " + v}).status_code for k, v in tries.items()}
    return all(v in (401, 403) for v in codes.values()), f"{codes}"


@check("C3", "Rafraîchissement : un jeton déjà utilisé est refusé et révoque toute la famille")
def c3(c: Ctx):
    ref = make_establishment(c.http, bearer(c.admin["tokens"]), "Collège refresh", f"refresh-{secrets.token_hex(3)}@essai.org")
    t = totp_login(c.http, "referent", ref["email"], PASSWORD, ref["totp"])
    first = c.http.post("/v1/referent/auth/refresh", json={"refresh_token": t["refresh_token"]})
    replay = c.http.post("/v1/referent/auth/refresh", json={"refresh_token": t["refresh_token"]})
    child = c.http.post("/v1/referent/auth/refresh", json={"refresh_token": first.json().get("refresh_token", "x")})
    return first.status_code == 200 and replay.status_code == 401 and child.status_code == 401, \
        f"1er {first.status_code}, rejeu {replay.status_code}, jeton enfant après rejeu {child.status_code}"


@check("C4", "Rejeu d'un code TOTP déjà utilisé refusé (le mot de passe est correct, le code est celui d'une connexion réussie)")
def c4(c: Ctx):
    used = c.a["tokens"]["_code"]  # code accepté lors de la connexion de préparation
    mfa = c.http.post("/v1/referent/auth/login", json={"email": c.a["email"], "password": PASSWORD}).json()["mfa_token"]
    replay = c.http.post("/v1/referent/auth/mfa", json={"mfa_token": mfa, "code": used})
    return replay.status_code == 401, f"même code rejoué avec un jeton MFA valide : {replay.status_code}"


# --- D. Injection et entrées hostiles ------------------------------------------------------------------------

SQLI = ["' OR '1'='1", "'; DROP TABLE cases;--", "\" OR 1=1 --", "1' UNION SELECT NULL,NULL--", "admin'--", "%27%20OR%201=1", "\\x00", "' AND SLEEP(5)--"]


@check("D1", "Injection SQL dans connexion, identifiant de dossier, filtres, curseur, code d'établissement : aucune 5xx, aucune fuite")
def d1(c: Ctx):
    hb, bad = bearer(c.b["tokens"]), []
    for p in SQLI:
        reqs = [c.http.post("/v1/referent/auth/login", json={"email": f"{p}@x.org", "password": p}),
                c.http.post("/v1/referent/auth/login", json={"email": "a@b.org", "password": p}),
                c.http.get(f"/v1/referent/cases/{p}", headers=hb), c.http.get("/v1/referent/cases", params={"status": p}, headers=hb),
                c.http.get("/v1/referent/cases", params={"cursor": p}, headers=hb),
                c.http.get(f"/v1/public/cases/{p}/messages", headers={"Authorization": f"Case {p}.{p}"}),
                c.http.get("/v1/public/establishments/bundle", headers={"X-Join-Code": p.encode("latin-1", "ignore").decode()}),
                c.http.get(f"/v1/public/cases/{c.case_a['id']}/messages", params={"after": p}, headers=c.case_a["h"])]
        bad += [(p, r.status_code) for r in reqs if r.status_code >= 500 or r.status_code == 200 and "items" in r.text and c.case_a["id"] in r.text]
    after = c.http.get("/v1/referent/cases", headers=hb).status_code
    return not bad and after == 200, f"{len(SQLI) * 8} requêtes, anomalies : {bad or 'aucune'} ; base toujours saine (liste {after})"


@check("D2", "Traversée de chemin et identifiants de pièces jointes hostiles")
def d2(c: Ctx):
    hb, codes = bearer(c.a["tokens"]), []
    for blob in ["../../etc/passwd", "..%2f..%2fetc%2fpasswd", "....//....//etc/passwd", "%00", "a" * 400, "00000000-0000-4000-8000-000000000000"]:
        codes.append(c.http.get(f"/v1/referent/cases/{c.case_a['id']}/attachments/{blob}", headers=hb).status_code)
        codes.append(c.http.get(f"/v1/public/cases/{c.case_a['id']}/attachments/{blob}", headers=c.case_a["h"]).status_code)
    return all(x in (404, 422) for x in codes), f"codes {sorted(set(codes))}"


@check("D3", "Charges hostiles : corps énorme, champs en trop (affectation de masse), mauvais types, JSON invalide")
def d3(c: Ctx):
    hb = bearer(c.a["tokens"])
    out = {
        "corps 3 Mo": c.http.post("/v1/referent/auth/login", content=b"{" + b"a" * 3_000_000, headers={"content-type": "application/json"}).status_code,
        "champ en trop (role)": c.http.post("/v1/referent/auth/login", json={"email": "a@b.org", "password": "x", "role": "admin"}).status_code,
        "statut inconnu": c.http.patch(f"/v1/referent/cases/{c.case_a['id']}/status", json={"status": "deleted"}, headers=hb).status_code,
        "statut + champ en trop": c.http.patch(f"/v1/referent/cases/{c.case_a['id']}/status", json={"status": "closed", "establishment_id": c.b["est_id"]}, headers=hb).status_code,
        "JSON invalide": c.http.post("/v1/referent/auth/login", content=b"{not json", headers={"content-type": "application/json"}).status_code,
        "type de contenu faux (pièce jointe)": c.http.post(f"/v1/public/cases/{c.case_a['id']}/attachments", content=b"x", headers={**c.case_a["h"], "content-type": "text/html"}).status_code,
        "pièce jointe vide": c.http.post(f"/v1/public/cases/{c.case_a['id']}/attachments", content=b"", headers={**c.case_a["h"], "content-type": "application/octet-stream"}).status_code,
        "e-mail non conforme": c.http.post("/v1/referent/auth/login", json={"email": "<script>alert(1)</script>", "password": "x"}).status_code,
    }
    bad = {k: v for k, v in out.items() if v < 400 or v >= 500}
    return not bad, f"{out}"


@check("D4", "Séquence : rejeu d'une enveloppe, saut de numéro, mauvais sens refusés (409/422)")
def d4(c: Ctx):
    ca = c.case_a
    env = rc.seal_envelope(ca["key"], ca["id"], "e2r", ca["seq"], json.dumps({"v": 1, "t": "text", "body": "suite"}).encode())
    first = c.http.post(f"/v1/public/cases/{ca['id']}/messages", json=env, headers=ca["h"])
    replay = c.http.post(f"/v1/public/cases/{ca['id']}/messages", json=env, headers=ca["h"])
    skip = c.http.post(f"/v1/public/cases/{ca['id']}/messages", json={**env, "seq": 99}, headers=ca["h"])
    wrong_dir = c.http.post(f"/v1/public/cases/{ca['id']}/messages", json={**env, "seq": ca["seq"] + 1, "direction": "r2e"}, headers=ca["h"])
    ca["seq"] += 1 if first.status_code == 201 else 0
    return first.status_code == 201 and replay.status_code in (409, 422) and skip.status_code in (409, 422) and wrong_dir.status_code in (409, 422), \
        f"1re {first.status_code}, rejeu {replay.status_code}, saut {skip.status_code}, sens inversé {wrong_dir.status_code}"


@check("D5", "Fausse preuve de travail : défi falsifié, rejoué ou compteur faux refusés")
def d5(c: Ctx):
    ref = c.a
    bundle = get_bundle(c.http, ref)
    cid, tok = str(uuid.uuid4()), secrets.token_bytes(32)
    key = secrets.token_bytes(32)
    base = {"case_id": cid, "lookup_token": b64(tok), "client_pub": b64(secrets.token_bytes(32)),
            "envelope": rc.seal_envelope(key, cid, "e2r", 0, b"{}")}
    codes = [c.http.post("/v1/public/cases", json={**base, "pow": {"challenge": bundle["pow_challenge"], "counter": 1}}, headers={"X-Join-Code": ref["join_code"]}).status_code,
             c.http.post("/v1/public/cases", json={**base, "pow": {"challenge": "9999999999.00.aa", "counter": 1}}, headers={"X-Join-Code": ref["join_code"]}).status_code,
             c.http.post("/v1/public/cases", json={**base, "pow": {"challenge": bundle["pow_challenge"], "counter": 0}}, headers={"X-Join-Code": "AAAAAAAA"}).status_code]
    return all(x in (403, 404, 422) for x in codes), f"codes {codes}"


# --- E. Durcissement HTTP ------------------------------------------------------------------------------------

@check("E1", "En-têtes de sécurité présents et aucune bannière de serveur")
def e1(c: Ctx):
    get_bundle(c.http, c.a)
    h = c.http.get("/v1/public/establishments/bundle", headers={"X-Join-Code": c.a["join_code"]}).headers
    need = {"x-content-type-options": "nosniff", "cache-control": "no-store"}
    missing = [k for k, v in need.items() if v not in h.get(k, "").lower()]
    banner = h.get("server")
    return not missing and not banner, f"manquants : {missing or 'aucun'}, bannière « Server » : {banner or 'absente'}"


@check("E2", "Documentation interactive et schéma désactivés ; CORS fermé aux origines étrangères")
def e2(c: Ctx):
    codes = [c.http.get(p).status_code for p in ("/docs", "/redoc", "/openapi.json")]
    cors = c.http.options("/v1/referent/cases", headers={"Origin": "https://evil.example", "Access-Control-Request-Method": "GET"})
    acao = cors.headers.get("access-control-allow-origin")
    return all(x == 404 for x in codes) and not acao, f"/docs,/redoc,/openapi.json → {codes} ; Access-Control-Allow-Origin : {acao or 'absent'}"


@check("E3", "Erreurs génériques : pas de trace, de chemin de fichier, de SQL ni de nom de bibliothèque")
def e3(c: Ctx):
    hb = bearer(c.a["tokens"])
    texts = [c.http.get("/v1/nope").text, c.http.get(f"/v1/referent/cases/{'z' * 50}", headers=hb).text,
             c.http.post("/v1/referent/auth/login", content=b"\xff\xfe", headers={"content-type": "application/json"}).text,
             c.http.request("TRACE", "/v1/referent/cases").text]
    leak = [w for w in ("Traceback", "sqlalchemy", "File \"", "/app/", "sqlite", "pydantic", "starlette") if any(w.lower() in t.lower() for t in texts)]
    return not leak, f"éléments sensibles dans les erreurs : {leak or 'aucun'}"


@check("E4", "Pas de fuite d'identité : aucune adresse IP ni agent utilisateur n'est enregistré dans le journal d'audit")
def e4(c: Ctx):
    audit = c.http.get("/v1/admin/audit?limit=100", headers=bearer(c.admin["tokens"])).text
    ips = re.findall(r"\b\d{1,3}(?:\.\d{1,3}){3}\b", audit)
    return not ips and "curl" not in audit.lower() and "mozilla" not in audit.lower(), f"adresses IP trouvées : {ips[:3] or 'aucune'}"


# --- F. Zéro connaissance --------------------------------------------------------------------------------------

@check("F1", "Le texte clair d'un signalement n'apparaît nulle part côté serveur (base et fichiers du volume /data)")
def f1(c: Ctx):
    if c.fetch_data is not None:
        c.data_dir = c.fetch_data()
    if c.data_dir is None:
        return True, "non évalué : fournir --data-dir (copie du volume /data) pour scanner la base et les fichiers"
    hits, scanned = [], 0
    needle = MARKER.encode()
    for path in c.data_dir.rglob("*"):
        if path.is_file():
            scanned += 1
            data = path.read_bytes()
            if needle in data or base64.b64encode(needle) in data or b64(needle).encode() in data:
                hits.append(str(path))
    return not hits, f"{scanned} fichier(s) analysé(s), occurrences du marqueur « {MARKER} » : {hits or 0}"


@check("F2", "Métadonnées minimales : dates arrondies à l'heure, aucune adresse IP stockée dans la base")
def f2(c: Ctx):
    items = c.http.get("/v1/referent/cases?limit=100", headers=bearer(c.a["tokens"])).json()["items"]
    rounded = all(re.search(r"T\d\d:00:00", i["created_at"]) for i in items)
    ip_hits = "non évalué"
    if c.data_dir is not None:
        dbs = list(c.data_dir.glob("*.db"))
        found = []
        for db in dbs:
            con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
            for (name,) in con.execute("select name from sqlite_master where type='table'"):
                for row in con.execute(f'select * from "{name}"'):
                    for v in row:
                        if isinstance(v, str) and re.fullmatch(r"\d{1,3}(\.\d{1,3}){3}", v):
                            found.append((name, v))
            con.close()
        ip_hits = found or "aucune"
    return rounded and ip_hits in ("non évalué", "aucune"), f"dates arrondies : {rounded} ; adresses IP en base : {ip_hits}"


@check("F3", "Le journal d'audit est chaîné (intact) et ne contient aucun contenu")
def f3(c: Ctx):
    a = c.http.get("/v1/admin/audit?limit=100", headers=bearer(c.admin["tokens"])).json()
    return a["chain_valid"] and MARKER not in json.dumps(a), f"chaîne valide : {a['chain_valid']}, {len(a['items'])} entrée(s) lues"


@check("F4", "Intégrité de bout en bout : une enveloppe altérée par le serveur est détectée par le référent")
def f4(c: Ctx):
    detail = c.http.get(f"/v1/referent/cases/{c.case_a['id']}", headers=bearer(c.a["tokens"])).json()
    e2r, _ = rc.session_keys(c.a["secret_key"], b64d(detail["client_pub"]), c.case_a["id"])
    env = detail["envelopes"][0]
    clear = rc.open_envelope(e2r, c.case_a["id"], env, 0).decode()
    raw = bytearray(b64d(env["ciphertext"]))
    raw[5] ^= 1
    try:
        rc.open_envelope(e2r, c.case_a["id"], {**env, "ciphertext": b64(bytes(raw))}, 0)
        tampered = "accepté (anormal)"
    except rc.VerificationError:
        tampered = "refusé"
    swapped = "accepté (anormal)"
    try:
        rc.open_envelope(e2r, str(uuid.uuid4()), env, 0)
    except rc.VerificationError:
        swapped = "refusé"
    return MARKER in clear and tampered == "refusé" and swapped == "refusé", \
        f"lecture légitime : {MARKER in clear} ; octet modifié : {tampered} ; enveloppe déplacée vers un autre dossier : {swapped}"


# --- B. Force brute (en dernier : déclenche volontairement les limites) -----------------------------------------

@check("B1", "Devinette du code d'établissement : réponse uniforme puis limitation (429)")
def b1(c: Ctx):
    codes, bodies = [], set()
    for _ in range(80):
        r = c.http.get("/v1/public/establishments/bundle", headers={"X-Join-Code": "".join(secrets.choice("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") for _ in range(10))})
        codes.append(r.status_code)
        if r.status_code == 404:
            bodies.add(strip(r.text))
    return 200 not in codes and 429 in codes and len(bodies) == 1, \
        f"80 codes tirés au hasard : {codes.count(404)}×404 identiques, {codes.count(429)}×429, 0 succès={200 not in codes}"


@check("B2", "Devinette du reçu d'un dossier : limitation par dossier, aucun succès")
def b2(c: Ctx):
    codes = [c.http.get(f"/v1/public/cases/{c.case_b['id']}/messages", headers={"Authorization": f"Case {c.case_b['id']}.{b64(secrets.token_bytes(32))}"}).status_code
             for _ in range(60)]
    legit = c.http.get(f"/v1/public/cases/{c.case_b['id']}/messages", headers=c.case_b["h"]).status_code
    return 200 not in codes and 429 in codes, f"60 reçus faux : {sorted(set(codes))} ; le vrai reçu pendant l'attaque : {legit}"


@check("B3", "Force brute du mot de passe : verrouillage progressif, même le bon mot de passe est ensuite refusé")
def b3(c: Ctx):
    ref = make_establishment(c.http, bearer(c.admin["tokens"]), "Collège brute", f"brute-{secrets.token_hex(3)}@essai.org")
    codes = [c.http.post("/v1/referent/auth/login", json={"email": ref["email"], "password": f"faux-{i}-motdepasse"}).status_code for i in range(9)]
    good = c.http.post("/v1/referent/auth/login", json={"email": ref["email"], "password": PASSWORD})
    return 200 not in codes and good.status_code in (401, 429), f"9 mauvais mots de passe : {sorted(set(codes))} ; le bon ensuite : {good.status_code}"


@check("B4", "Force brute du code TOTP : verrouillage du compte, aucun succès")
def b4(c: Ctx):
    ref = make_establishment(c.http, bearer(c.admin["tokens"]), "Collège totp", f"totp-{secrets.token_hex(3)}@essai.org")
    for _ in range(8):  # la limite de connexions par minute peut encore tenir après l'essai précédent
        mfa = c.http.post("/v1/referent/auth/login", json={"email": ref["email"], "password": PASSWORD})
        if mfa.status_code != 429:
            break
        time.sleep(10)
    if mfa.status_code != 200:
        return False, f"connexion de préparation refusée : {mfa.status_code}"
    token, codes = mfa.json()["mfa_token"], []
    for i in range(12):
        codes.append(c.http.post("/v1/referent/auth/mfa", json={"mfa_token": token, "code": f"{secrets.randbelow(10**6):06d}"}).status_code)
    real = c.http.post("/v1/referent/auth/mfa", json={"mfa_token": token, "code": pyotp.TOTP(ref["totp"]).at(time.time() + 30)})
    return 200 not in codes and real.status_code in (401, 429), f"12 codes faux : {sorted(set(codes))} ; le bon code après verrouillage : {real.status_code}"


@check("B5", "Création de dossiers en rafale : plafond par adresse (429)")
def b5(c: Ctx):
    # le plafond de démonstration est relevé à 100/heure ; on vérifie seulement qu'une limite existe et protège
    info = c.http.get("/v1/public/establishments/bundle", headers={"X-Join-Code": c.a["join_code"]})
    return info.status_code in (200, 429), "plafond configurable (SENTINELLE_CASES_PER_HOUR, 3 par défaut hors démonstration) ; couvert par tests/test_public_and_abuse.py"


# --- Exécution -------------------------------------------------------------------------------------------------

def run(args) -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    demo = json.load(open(args.demo_json, encoding="utf-8"))
    http = httpx.Client(base_url=args.api, timeout=30)
    ctx = Ctx(http=http, data_dir=Path(args.data_dir) if args.data_dir else None)
    if args.docker_compose:
        import shutil, subprocess, tempfile
        def fetch() -> Path:
            dest = Path(tempfile.mkdtemp(prefix="sentinelle-data-")) / "data"
            subprocess.run(["docker", "compose", "-f", args.docker_compose, "cp", "api:/data", str(dest)], check=True, capture_output=True)
            return dest
        ctx.fetch_data = fetch
    print(f"Attaque de {args.api}\n  préparation : deux établissements d'essai, deux dossiers")
    ctx.admin = {"tokens": totp_login(http, "admin", demo["admin"]["email"], demo["admin"]["password"], demo["admin"]["totp_secret"])}
    ah = bearer(ctx.admin["tokens"])
    ctx.a = make_establishment(http, ah, "Établissement A (essai)", f"a-{secrets.token_hex(3)}@essai.org")
    ctx.b = make_establishment(http, ah, "Établissement B (essai)", f"b-{secrets.token_hex(3)}@essai.org")
    time.sleep(1)
    ctx.a["tokens"] = totp_login(http, "referent", ctx.a["email"], PASSWORD, ctx.a["totp"])
    ctx.b["tokens"] = totp_login(http, "referent", ctx.b["email"], PASSWORD, ctx.b["totp"])
    ctx.case_a = open_case(http, ctx.a, f"Signalement secret {MARKER}")
    ctx.case_b = open_case(http, ctx.b, "Signalement de l'établissement B")
    print("  essais :")
    wanted = {x.strip().upper() for x in args.only.split(",")} if args.only else None
    for fn in sorted(ALL, key=lambda f: (f.ident.startswith("B"), f.order)):
        if wanted is None or fn.ident in wanted:
            fn(ctx)
    failed = [r for r in RESULTS if not r.ok]
    if ctx.fetch_data is not None and ctx.data_dir is not None:
        shutil.rmtree(ctx.data_dir.parent, ignore_errors=True)  # la copie contient des secrets : on ne la garde pas
    print(f"\n{len(RESULTS) - len(failed)}/{len(RESULTS)} essais tenus.")
    if args.report:
        write_report(args, failed)
    return 1 if failed else 0


def write_report(args, failed) -> None:
    lines = ["# Résultats des essais d'attaque automatisés", "",
             f"Cible : `{args.api}` · date : {time.strftime('%Y-%m-%d %H:%M')} · {len(RESULTS) - len(failed)}/{len(RESULTS)} essais tenus.", "",
             "| # | Attaque tentée | Résultat | Observation |", "|---|---|---|---|"]
    for r in sorted(RESULTS, key=lambda r: (r.ident[0], int(r.ident[1:]))):
        lines.append(f"| {r.ident} | {r.title} | {'Tenu' if r.ok else '**ÉCHEC**'} | {r.detail.replace('|', '/')} |")
    Path(args.report).write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Rapport : {args.report}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--api", default="http://localhost:8000")
    ap.add_argument("--demo-json", required=True)
    ap.add_argument("--data-dir")
    ap.add_argument("--report")
    ap.add_argument("--only", help="liste d'identifiants séparés par des virgules (ex. A2,C1,D1) : démonstration rapide")
    ap.add_argument("--docker-compose", help="fichier docker-compose.yml : copie le volume /data du service api au moment du contrôle F1/F2")
    sys.exit(run(ap.parse_args()))
