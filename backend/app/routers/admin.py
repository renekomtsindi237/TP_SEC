"""Surface /v1/admin : gestion des établissements et des comptes. Aucune route ne renvoie de contenu."""
from __future__ import annotations

from collections import Counter
from datetime import timedelta

from fastapi import APIRouter, Depends, Query
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from .. import audit, clock
from ..config import Settings
from ..deps import Principal, get_db, get_settings, staff_principal
from ..errors import ProblemError, not_found
from ..models import AuditEntry, Case, Establishment, Invitation, Staff
from ..schemas import (AuditEntryOut, AuditOut, EstablishmentCreatedOut, EstablishmentCreateIn,
                       EstablishmentOut, EstablishmentUpdateIn, InviteIn, InviteOut, JoinCodeOut,
                       OkOut, StatsOut)
from ..security import is_uuid4, new_opaque_token, new_uuid, sha256_hex
from ..services import join_code_hash, new_join_code
from .staff_auth import build_auth_router

router = APIRouter(prefix="/v1/admin", tags=["admin"])
router.include_router(build_auth_router("admin", "/auth"))
current = staff_principal("admin")
INVITATION_TTL_S = 72 * 3600


def _est_out(db: Session, est: Establishment) -> EstablishmentOut:
    count = db.execute(select(func.count()).select_from(Staff).where(
        Staff.establishment_id == est.id, Staff.role == "referent", Staff.active.is_(True))).scalar_one()
    return EstablishmentOut(id=est.id, name=est.name, active=est.active,
                            has_referent_key=est.referent_pub is not None, referent_count=count)


def _get_est(db: Session, est_id: str) -> Establishment:
    est = db.get(Establishment, est_id) if is_uuid4(est_id) else None
    if est is None:
        raise not_found()
    return est


@router.post("/establishments", status_code=201, response_model=EstablishmentCreatedOut)
def create_establishment(body: EstablishmentCreateIn, who: Principal = Depends(current),
                         db: Session = Depends(get_db), settings: Settings = Depends(get_settings)):
    code = new_join_code()
    est = Establishment(id=new_uuid(), name=body.name.strip(),
                        join_code_hash=join_code_hash(settings.server_secret, code),
                        created_at=clock.now())
    db.add(est)
    audit.record(db, who.staff_id, "etablissement.creation", est.id)
    db.commit()
    return EstablishmentCreatedOut(**_est_out(db, est).model_dump(), join_code=code)


@router.get("/establishments", response_model=list[EstablishmentOut])
def list_establishments(who: Principal = Depends(current), db: Session = Depends(get_db)):
    return [_est_out(db, e) for e in db.execute(select(Establishment).order_by(Establishment.name)).scalars()]


@router.patch("/establishments/{est_id}", response_model=EstablishmentOut)
def update_establishment(est_id: str, body: EstablishmentUpdateIn, who: Principal = Depends(current),
                         db: Session = Depends(get_db)):
    est = _get_est(db, est_id)
    if body.name is not None:
        est.name = body.name.strip()
    if body.active is not None:
        est.active = body.active
    audit.record(db, who.staff_id, "etablissement.modification", est.id)
    db.commit()
    return _est_out(db, est)


@router.post("/establishments/{est_id}/join-code:rotate", response_model=JoinCodeOut)
def rotate_join_code(est_id: str, who: Principal = Depends(current), db: Session = Depends(get_db),
                     settings: Settings = Depends(get_settings)):
    est = _get_est(db, est_id)
    code = new_join_code()
    est.join_code_hash = join_code_hash(settings.server_secret, code)
    audit.record(db, who.staff_id, "etablissement.code_rotation", est.id)
    db.commit()
    return JoinCodeOut(join_code=code)


@router.post("/establishments/{est_id}/referents:invite", status_code=201, response_model=InviteOut)
def invite_referent(est_id: str, body: InviteIn, who: Principal = Depends(current),
                    db: Session = Depends(get_db)):
    est = _get_est(db, est_id)
    email = body.email.lower()
    if db.execute(select(Staff).where(Staff.email == email)).scalar_one_or_none() is not None:
        raise ProblemError(409)
    staff = Staff(id=new_uuid(), role="referent", email=email, establishment_id=est.id,
                  active=False, created_at=clock.now())
    token = new_opaque_token()
    inv = Invitation(id=new_uuid(), token_hash=sha256_hex(token), staff_id=staff.id,
                     expires_at=clock.after(INVITATION_TTL_S))
    db.add_all([staff, inv])
    audit.record(db, who.staff_id, "referent.invitation", staff.id)
    db.commit()
    return InviteOut(referent_id=staff.id, invitation_token=token, expires_at=inv.expires_at.isoformat() + "Z")


@router.post("/referents/{referent_id}:revoke", response_model=OkOut)
def revoke_referent(referent_id: str, who: Principal = Depends(current), db: Session = Depends(get_db)):
    from ..models import RefreshToken
    from sqlalchemy import update
    staff = db.get(Staff, referent_id) if is_uuid4(referent_id) else None
    if staff is None or staff.role != "referent":
        raise not_found()
    staff.active = False
    db.execute(update(RefreshToken).where(RefreshToken.staff_id == staff.id).values(revoked=True))
    audit.record(db, who.staff_id, "referent.revocation", staff.id)
    db.commit()
    return OkOut()


@router.get("/stats", response_model=StatsOut)
def stats(who: Principal = Depends(current), db: Session = Depends(get_db)):
    """Agrégats uniquement : jamais d'identifiant de dossier."""
    by_status = Counter()
    by_week = Counter()
    for status, created in db.execute(select(Case.status, Case.created_at)):
        by_status[status] += 1
        year, week, _ = created.isocalendar()
        by_week[f"{year}-W{week:02d}"] += 1
    since = clock.now() - timedelta(hours=24)
    alerts = {a: 0 for a in ("login.echec", "mfa.echec", "refresh.reutilisation")}
    for (action,) in db.execute(select(AuditEntry.action).where(AuditEntry.at >= since,
                                                                AuditEntry.action.in_(list(alerts)))):
        alerts[action] += 1
    return StatsOut(cases_by_status=dict(by_status), cases_by_week=dict(sorted(by_week.items())), alerts_24h=alerts)


@router.get("/audit", response_model=AuditOut)
def read_audit(cursor: int | None = Query(default=None, ge=1), limit: int = Query(default=100, ge=1, le=200),
               who: Principal = Depends(current), db: Session = Depends(get_db)):
    stmt = select(AuditEntry).order_by(AuditEntry.id.desc()).limit(limit + 1)
    if cursor:
        stmt = stmt.where(AuditEntry.id < cursor)
    rows = list(db.execute(stmt).scalars())
    more = len(rows) > limit
    rows = rows[:limit]
    return AuditOut(chain_valid=audit.verify_chain(db),
                    items=[AuditEntryOut(id=r.id, at=r.at.isoformat() + "Z", actor=r.actor,
                                         action=r.action, target=r.target, hash=r.hash) for r in rows],
                    next_cursor=str(rows[-1].id) if more and rows else None)
