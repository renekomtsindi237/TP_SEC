"""Dépendances FastAPI : session, limitation de débit, authentification élève et personnel."""
from __future__ import annotations

import hmac
from dataclasses import dataclass
from typing import Callable, Iterator

from fastapi import Depends, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from .config import Settings
from .errors import ProblemError, not_found
from .models import Case, Staff
from .security import b64d, decode_jwt, ip_key, is_uuid4, sha256_hex


def get_settings(request: Request) -> Settings:
    return request.app.state.settings


def get_db(request: Request) -> Iterator[Session]:
    db = request.app.state.session_factory()
    try:
        yield db
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()


def client_key(request: Request) -> str:
    host = request.client.host if request.client else "unknown"
    return ip_key(request.app.state.settings.server_secret, host)


def throttle(request: Request, name: str, key: str, limit: int, window_s: float) -> None:
    if not request.app.state.limiter.allow(f"{name}:{key}", limit, window_s):
        raise ProblemError(429, {"Retry-After": str(int(window_s))})


def ip_limit(name: str, attr: str, window_s: float):
    """Limite par IP éphémère, évaluée AVANT la validation du corps (les requêtes invalides comptent)."""

    def dependency(request: Request) -> None:
        settings = request.app.state.settings
        throttle(request, name, client_key(request), getattr(settings, attr), window_s)

    return dependency


# --- Élève (reçu) ------------------------------------------------------------------------

def student_case(case_id: str, request: Request, db: Session = Depends(get_db),
                 settings: Settings = Depends(get_settings)) -> Case:
    """`Authorization: Case <case_id>.<lookup_token>`. Tout échec = 404 identique."""
    throttle(request, "case-auth", case_id[:36], settings.case_auth_per_min, 60)
    header = request.headers.get("authorization", "")
    prefix = "Case "
    candidate_hash = "0" * 64
    parsed_id = ""
    if header.startswith(prefix) and "." in header:
        parsed_id, _, token = header[len(prefix):].partition(".")
        try:
            candidate_hash = sha256_hex(b64d(token, 32))
        except ValueError:
            parsed_id = ""
    case = db.get(Case, case_id) if is_uuid4(case_id) else None
    stored = case.lookup_hash if case else "f" * 64  # comparaison factice : durée comparable
    ok = hmac.compare_digest(stored, candidate_hash) and case is not None and parsed_id == case_id
    if not ok:
        raise not_found()
    return case


# --- Personnel ------------------------------------------------------------------------------

@dataclass(frozen=True)
class Principal:
    staff_id: str
    role: str
    establishment_id: str | None


def staff_principal(role: str) -> Callable[..., Principal]:
    """Chaque surface a sa clé et son audience : un jeton admin ne passe jamais côté référent."""

    def dependency(request: Request, db: Session = Depends(get_db),
                   settings: Settings = Depends(get_settings)) -> Principal:
        header = request.headers.get("authorization", "")
        if not header.startswith("Bearer "):
            raise ProblemError(401, {"WWW-Authenticate": "Bearer"})
        secret = settings.referent_jwt_secret if role == "referent" else settings.admin_jwt_secret
        claims = decode_jwt(secret, header[7:], issuer=settings.issuer, audience=role)
        if not claims:
            raise ProblemError(401, {"WWW-Authenticate": "Bearer"})
        staff = db.execute(select(Staff).where(Staff.id == claims["sub"])).scalar_one_or_none()
        if staff is None or not staff.active or staff.role != role:
            raise ProblemError(401, {"WWW-Authenticate": "Bearer"})
        if role == "referent" and staff.establishment_id != claims.get("est"):
            raise ProblemError(401, {"WWW-Authenticate": "Bearer"})
        return Principal(staff.id, role, staff.establishment_id)

    return dependency
