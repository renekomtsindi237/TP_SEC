"""Surface /v1/referent : un référent ne voit que les dossiers de son établissement (404 sinon)."""
from __future__ import annotations

from typing import Literal

from fastapi import APIRouter, Depends, Query, Request, Response
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from .. import audit, clock
from ..config import Settings
from ..deps import Principal, client_key, get_db, get_settings, staff_principal, throttle
from ..domain import Status, can_transition
from ..errors import ProblemError, not_found
from ..models import Blob, Case, Envelope, Establishment, Invitation, ReferentKey, Staff
from ..schemas import (ActivationConfirmIn, ActivationIn, ActivationOut, BlobInfoOut,
                       CaseDetailOut, CaseListOut, CaseSummaryOut, EnvelopeIn, EnvelopeOut, KeyListOut,
                       KeyOut, KeyRetireIn, KeyRotateIn, OkOut, StatusIn, StatusOut)
from ..security import (b64d, b64e, is_uuid4, new_totp_secret, new_uuid, hash_password, password_ok,
                        sha256_hex, totp_uri, verify_totp)
from ..services import (CaseRepository, add_envelope, blob_path, decode_cursor, encode_cursor,
                        envelope_out, key_retired)
from .staff_auth import build_auth_router

router = APIRouter(prefix="/v1/referent", tags=["referent"])
router.include_router(build_auth_router("referent", "/auth"))
current = staff_principal("referent")


def _iso(d) -> str:
    return d.isoformat() + "Z"


# --- Activation d'un compte invité ---------------------------------------------------------------

def _pending_invitation(db: Session, token: str) -> tuple[Invitation, Staff]:
    inv = db.execute(select(Invitation).where(Invitation.token_hash == sha256_hex(token))).scalar_one_or_none()
    if inv is None or inv.used or inv.expires_at < clock.now():
        raise not_found()
    staff = db.get(Staff, inv.staff_id)
    if staff is None or staff.role != "referent" or staff.active:
        raise not_found()
    return inv, staff


@router.post("/activation", response_model=ActivationOut)
def activate(body: ActivationIn, request: Request, db: Session = Depends(get_db),
             settings: Settings = Depends(get_settings)):
    throttle(request, "activation", client_key(request), 10, 60)
    _, staff = _pending_invitation(db, body.invitation_token)
    if not password_ok(body.password):
        raise ProblemError(422)
    est = db.get(Establishment, staff.establishment_id)
    pub = b64d(body.referent_pub)
    if est.referent_pub is not None and est.referent_pub != pub:
        raise ProblemError(409)  # une seule clé par établissement ; la rotation est une procédure à part
    est.referent_pub = pub
    if db.execute(select(ReferentKey).where(ReferentKey.establishment_id == est.id,
                                            ReferentKey.pub == pub)).scalar_one_or_none() is None:
        db.add(ReferentKey(id=new_uuid(), establishment_id=est.id, pub=pub, rank=1,
                           created_at=clock.round_to_hour(clock.now())))
    staff.password_hash = hash_password(body.password)
    staff.totp_secret = new_totp_secret()
    db.commit()
    return ActivationOut(totp_secret=staff.totp_secret, totp_uri=totp_uri(staff.totp_secret, staff.email))


@router.post("/activation/confirm", response_model=OkOut)
def confirm_activation(body: ActivationConfirmIn, request: Request, db: Session = Depends(get_db)):
    throttle(request, "activation", client_key(request), 10, 60)
    inv, staff = _pending_invitation(db, body.invitation_token)
    if not staff.totp_secret or not staff.password_hash:
        raise not_found()
    step = verify_totp(staff.totp_secret, body.code, 0)
    if step is None:
        raise ProblemError(401)
    staff.last_totp_step = step
    staff.totp_confirmed = True
    staff.active = True
    inv.used = True
    audit.record(db, staff.id, "compte.active")
    db.commit()
    return OkOut()


# --- Dossiers ----------------------------------------------------------------------------------------

@router.get("/cases", response_model=CaseListOut)
def list_cases(status: Literal["new", "in_review", "awaiting_student", "resolved", "closed"] | None = None,
               cursor: str | None = Query(default=None, max_length=200),
               limit: int = Query(default=50, ge=1, le=100),
               who: Principal = Depends(current), db: Session = Depends(get_db)):
    repo = CaseRepository(db, who.establishment_id or "")
    parsed = decode_cursor(cursor, 2) if cursor else None
    rows = repo.page(status, parsed, limit + 1)
    more = len(rows) > limit
    rows = rows[:limit]
    counts = dict(db.execute(select(Envelope.case_id, func.count()).where(
        Envelope.case_id.in_([c.id for c in rows])).group_by(Envelope.case_id)).all()) if rows else {}
    items = [CaseSummaryOut(case_id=c.id, status=c.status, created_at=_iso(c.created_at),
                            updated_at=_iso(c.updated_at), message_count=counts.get(c.id, 0)) for c in rows]
    nxt = encode_cursor(rows[-1].created_at.isoformat(), rows[-1].id) if more and rows else None
    return CaseListOut(items=items, next_cursor=nxt)


def _scoped_case(db: Session, who: Principal, case_id: str) -> Case:
    case = CaseRepository(db, who.establishment_id or "").get(case_id)
    if case is None:
        raise not_found()  # autre établissement ou inexistant : indiscernable
    return case


@router.get("/cases/{case_id}", response_model=CaseDetailOut)
def read_case(case_id: str, who: Principal = Depends(current), db: Session = Depends(get_db)):
    case = _scoped_case(db, who, case_id)
    envelopes = db.execute(select(Envelope).where(Envelope.case_id == case.id)
                           .order_by(Envelope.seq)).scalars().all()
    blobs = db.execute(select(Blob).where(Blob.case_id == case.id)).scalars().all()
    audit.record(db, who.staff_id, "dossier.lecture", case.id)
    db.commit()
    return CaseDetailOut(case_id=case.id, status=case.status, client_pub=b64e(case.client_pub),
                         referent_pub=b64e(case.referent_pub) if case.referent_pub else None,
                         envelopes=[envelope_out(e) for e in envelopes],
                         blobs=[BlobInfoOut(blob_id=b.id, size=b.size) for b in blobs])


@router.post("/cases/{case_id}/messages", status_code=201, response_model=EnvelopeOut)
def reply(case_id: str, body: EnvelopeIn, who: Principal = Depends(current),
          db: Session = Depends(get_db), settings: Settings = Depends(get_settings)):
    case = _scoped_case(db, who, case_id)
    if Status(case.status) is Status.CLOSED or key_retired(db, case):
        raise ProblemError(409)
    row = add_envelope(db, case, body, "r2e", settings)
    audit.record(db, who.staff_id, "dossier.reponse", case.id)
    db.commit()
    return envelope_out(row)


@router.patch("/cases/{case_id}/status", response_model=StatusOut)
def change_status(case_id: str, body: StatusIn, who: Principal = Depends(current),
                  db: Session = Depends(get_db)):
    case = _scoped_case(db, who, case_id)
    target = Status(body.status)
    if not can_transition(Status(case.status), target):
        raise ProblemError(409)
    audit.record(db, who.staff_id, f"dossier.statut:{case.status}>{target.value}", case.id)
    case.status = target.value
    case.updated_at = clock.round_to_hour(clock.now())
    db.commit()
    return StatusOut(status=case.status)


@router.get("/cases/{case_id}/attachments/{blob_id}")
def read_attachment(case_id: str, blob_id: str, who: Principal = Depends(current),
                    db: Session = Depends(get_db), settings: Settings = Depends(get_settings)):
    case = _scoped_case(db, who, case_id)
    blob = db.get(Blob, blob_id) if is_uuid4(blob_id) else None
    if blob is None or blob.case_id != case.id:
        raise not_found()
    path = blob_path(settings, blob.id)
    if not path.is_file():
        raise not_found()
    audit.record(db, who.staff_id, "dossier.piece_jointe", case.id)
    db.commit()
    return Response(content=path.read_bytes(), media_type="application/octet-stream")


# --- Rotation des clés ---------------------------------------------------------------------------------
# Chaque dossier est lié à la clé du référent en vigueur à sa création (« époque »). La rotation ajoute une
# nouvelle clé pour les nouveaux dossiers ; la destruction d'une ancienne clé (côté référent) limite ce qu'une
# fuite ultérieure peut exposer. Les deux actions exigent un code TOTP frais (réauthentification).

def _step_up(db: Session, who: Principal, request: Request, code: str) -> Establishment:
    throttle(request, "key-op", who.staff_id, 10, 60)
    staff = db.get(Staff, who.staff_id)
    step = verify_totp(staff.totp_secret or "", code, staff.last_totp_step) if staff else None
    if step is None:
        raise ProblemError(401)
    staff.last_totp_step = step
    return db.get(Establishment, who.establishment_id)


def _key_out(db: Session, est: Establishment, k: ReferentKey) -> KeyOut:
    counts = dict(db.execute(select(Case.status, func.count()).where(
        Case.establishment_id == est.id, Case.referent_pub == k.pub).group_by(Case.status)).all())
    return KeyOut(id=k.id, pub=b64e(k.pub), created_at=_iso(k.created_at),
                  retired_at=_iso(k.retired_at) if k.retired_at else None,
                  current=est.referent_pub == k.pub, cases=counts)


@router.get("/keys", response_model=KeyListOut)
def list_keys(who: Principal = Depends(current), db: Session = Depends(get_db)):
    est = db.get(Establishment, who.establishment_id)
    rows = db.execute(select(ReferentKey).where(ReferentKey.establishment_id == est.id)
                      .order_by(ReferentKey.rank)).scalars().all()
    return KeyListOut(items=[_key_out(db, est, k) for k in rows])


@router.post("/keys/rotate", status_code=201, response_model=KeyOut)
def rotate_key(body: KeyRotateIn, request: Request, who: Principal = Depends(current),
               db: Session = Depends(get_db)):
    est = _step_up(db, who, request, body.code)
    pub = b64d(body.new_pub)
    if db.execute(select(ReferentKey).where(ReferentKey.establishment_id == est.id,
                                            ReferentKey.pub == pub)).scalar_one_or_none() is not None:
        raise ProblemError(409)  # une clé déjà vue (même retirée) n'est jamais réutilisée
    last = db.execute(select(func.max(ReferentKey.rank)).where(ReferentKey.establishment_id == est.id)).scalar() or 0
    k = ReferentKey(id=new_uuid(), establishment_id=est.id, pub=pub, rank=last + 1,
                    created_at=clock.round_to_hour(clock.now()))
    db.add(k)
    est.referent_pub = pub
    audit.record(db, who.staff_id, "cle.rotation", est.id)
    db.commit()
    return _key_out(db, est, k)


@router.post("/keys/{key_id}/retire", response_model=KeyOut)
def retire_key(key_id: str, body: KeyRetireIn, request: Request, who: Principal = Depends(current),
               db: Session = Depends(get_db)):
    est = _step_up(db, who, request, body.code)
    k = db.get(ReferentKey, key_id) if is_uuid4(key_id) else None
    if k is None or k.establishment_id != est.id:
        raise not_found()
    if est.referent_pub == k.pub or k.retired_at is not None:
        raise ProblemError(409)  # on ne détruit pas la clé en vigueur, ni deux fois
    open_cases = db.execute(select(func.count()).select_from(Case).where(
        Case.establishment_id == est.id, Case.referent_pub == k.pub,
        Case.status.in_(["new", "in_review", "awaiting_student"]))).scalar_one()
    if open_cases:
        raise ProblemError(409)  # des dossiers ouverts ont encore besoin de cette clé
    k.retired_at = clock.round_to_hour(clock.now())
    audit.record(db, who.staff_id, "cle.destruction", est.id)
    db.commit()
    return _key_out(db, est, k)
