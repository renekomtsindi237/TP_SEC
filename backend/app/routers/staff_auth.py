"""Authentification du personnel (référent et admin) : mot de passe Argon2id + TOTP obligatoire,
refresh token opaque avec rotation et détection de réutilisation."""
from __future__ import annotations

from datetime import timedelta

from fastapi import APIRouter, Depends, Request
from sqlalchemy import select, update
from sqlalchemy.orm import Session

from .. import audit, clock
from ..config import Settings
from ..deps import client_key, get_db, get_settings, throttle
from ..errors import ProblemError
from ..models import RefreshToken, Staff
from ..schemas import LoginIn, MfaChallengeOut, MfaIn, OkOut, RefreshIn, TokensOut
from ..security import (decode_jwt, encode_jwt, new_opaque_token, new_uuid, sha256_hex,
                        verify_password, verify_totp)

LOCK_AFTER = 5


def _register_failure(staff: Staff | None) -> None:
    if staff is None:
        return
    staff.failed_count += 1
    if staff.failed_count >= LOCK_AFTER:
        delay = min(30 * 2 ** (staff.failed_count - LOCK_AFTER), 3600)
        staff.locked_until = clock.after(delay)


def _secret(settings: Settings, role: str) -> str:
    return settings.referent_jwt_secret if role == "referent" else settings.admin_jwt_secret


def _issue(db: Session, settings: Settings, staff: Staff, family: str, expires_at) -> TokensOut:
    access = encode_jwt(_secret(settings, staff.role), issuer=settings.issuer, audience=staff.role,
                        subject=staff.id, ttl_s=settings.access_ttl_s,
                        extra={"est": staff.establishment_id})
    refresh = new_opaque_token()
    db.add(RefreshToken(id=new_uuid(), staff_id=staff.id, family_id=family,
                        token_hash=sha256_hex(refresh), expires_at=expires_at))
    return TokensOut(access_token=access, refresh_token=refresh, expires_in=settings.access_ttl_s)


def build_auth_router(role: str, prefix: str) -> APIRouter:
    router = APIRouter(prefix=prefix, tags=[f"{role}-auth"])

    @router.post("/login", response_model=MfaChallengeOut)
    def login(body: LoginIn, request: Request, db: Session = Depends(get_db),
              settings: Settings = Depends(get_settings)):
        throttle(request, f"{role}-login", client_key(request), settings.staff_login_per_min_per_ip, 60)
        staff = db.execute(select(Staff).where(Staff.email == body.email.lower(),
                                               Staff.role == role)).scalar_one_or_none()
        locked = bool(staff and staff.locked_until and staff.locked_until > clock.now())
        usable = staff is not None and staff.active and not locked
        ok = verify_password(staff.password_hash if usable else None, body.password)
        if not (usable and ok):
            if staff is not None and not locked:
                _register_failure(staff)
            audit.record(db, staff.id if staff else "inconnu", "login.echec")
            db.commit()
            raise ProblemError(401)  # même réponse : compte absent, verrouillé ou mauvais mot de passe
        token = encode_jwt(_secret(settings, role), issuer=settings.issuer, audience=f"mfa-{role}",
                           subject=staff.id, ttl_s=settings.mfa_ttl_s)
        return MfaChallengeOut(mfa_token=token)

    @router.post("/mfa", response_model=TokensOut)
    def mfa(body: MfaIn, request: Request, db: Session = Depends(get_db),
            settings: Settings = Depends(get_settings)):
        throttle(request, f"{role}-mfa", client_key(request), settings.staff_login_per_min_per_ip, 60)
        claims = decode_jwt(_secret(settings, role), body.mfa_token, issuer=settings.issuer,
                            audience=f"mfa-{role}")
        staff = db.get(Staff, claims["sub"]) if claims else None
        if staff is None or not staff.active or staff.role != role or not staff.totp_secret \
                or (staff.locked_until and staff.locked_until > clock.now()):
            raise ProblemError(401)
        step = verify_totp(staff.totp_secret, body.code, staff.last_totp_step)
        if step is None:
            _register_failure(staff)
            audit.record(db, staff.id, "mfa.echec")
            db.commit()
            raise ProblemError(401)
        staff.last_totp_step = step
        staff.failed_count = 0
        staff.locked_until = None
        tokens = _issue(db, settings, staff, new_uuid(), clock.after(settings.refresh_ttl_s))
        audit.record(db, staff.id, "login.ok")
        db.commit()
        return tokens

    @router.post("/refresh", response_model=TokensOut)
    def refresh(body: RefreshIn, db: Session = Depends(get_db),
                settings: Settings = Depends(get_settings)):
        row = db.execute(select(RefreshToken).where(
            RefreshToken.token_hash == sha256_hex(body.refresh_token))).scalar_one_or_none()
        if row is None or row.revoked:
            raise ProblemError(401)
        if row.used:
            # Réutilisation d'un jeton déjà tourné : vol probable, on révoque toute la famille.
            db.execute(update(RefreshToken).where(RefreshToken.family_id == row.family_id)
                       .values(revoked=True))
            audit.record(db, row.staff_id, "refresh.reutilisation")
            db.commit()
            raise ProblemError(401)
        staff = db.get(Staff, row.staff_id)
        if row.expires_at < clock.now() or staff is None or not staff.active or staff.role != role:
            raise ProblemError(401)
        row.used = True
        tokens = _issue(db, settings, staff, row.family_id, row.expires_at)  # durée absolue conservée
        db.commit()
        return tokens

    @router.post("/logout", response_model=OkOut)
    def logout(body: RefreshIn, db: Session = Depends(get_db)):
        row = db.execute(select(RefreshToken).where(
            RefreshToken.token_hash == sha256_hex(body.refresh_token))).scalar_one_or_none()
        if row is not None:
            db.execute(update(RefreshToken).where(RefreshToken.family_id == row.family_id)
                       .values(revoked=True))
            db.commit()
        return OkOut()

    return router


__all__ = ["build_auth_router", "timedelta"]
