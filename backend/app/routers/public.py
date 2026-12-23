"""Surface /v1/public : élève anonyme. Aucun compte ; accès par reçu (lookup_token)."""
from __future__ import annotations

import os
import re

from fastapi import APIRouter, Depends, Header, Request, Response
from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import clock
from ..config import Settings
from ..deps import get_db, get_settings, ip_limit, student_case
from ..domain import Status, accepts_messages
from ..errors import ProblemError, not_found
from ..models import Blob, Case, Envelope, Establishment, ReferentKey
from ..schemas import (BlobCreatedOut, BundleOut, CaseCreatedOut, CreateCaseIn, EnvelopeIn,
                       EnvelopeOut, EstablishmentHit, StudentMessagesOut)
from ..security import b64d, b64e, is_uuid4, new_uuid, pow_challenge, pow_valid, sha256_hex
from ..services import (add_envelope, blob_path, envelope_out, fold, join_code_hash, key_retired, purge_case)

router = APIRouter(prefix="/v1/public", tags=["public"])
# Forme tolérée : lettres, chiffres, espaces, tirets (ancien code de 10 caractères ou quatre mots) ; l'application envoie la forme canonique.
_CODE_RE = re.compile(r"^[A-Za-z0-9 _.\-]{6,64}$")


def _establishment_by_code(db: Session, settings: Settings, code: str | None) -> Establishment:
    """Établissement désigné par son code (quatre mots) ou, après une recherche par nom, par « est:<identifiant> »."""
    if code and code.startswith("est:"):
        ident = code[4:]
        est = db.get(Establishment, ident) if is_uuid4(ident) else None
    elif not code or not _CODE_RE.match(code):
        raise not_found()
    else:
        est = db.execute(select(Establishment).where(
            Establishment.join_code_hash == join_code_hash(settings.server_secret, code))).scalar_one_or_none()
    if est is None or not est.active or est.referent_pub is None:
        raise not_found()
    return est


@router.get("/establishments/search", response_model=list[EstablishmentHit],
            dependencies=[Depends(ip_limit("search", "search_per_min_per_ip", 60))])
def search_establishments(q: str = "", db: Session = Depends(get_db)):
    """Recherche par nom (sans accents ni majuscules). Trois lettres au moins ; huit résultats au plus ;
    seuls les établissements actifs qui ont un référent sont listés. Ne révèle ni code ni clé."""
    needle = fold(q).strip()
    if len(needle) < 3 or len(q) > 80:
        return []
    rows = db.execute(select(Establishment).where(Establishment.active.is_(True))
                      .where(Establishment.referent_pub.is_not(None)).limit(5000)).scalars().all()
    hits = sorted((e for e in rows if needle in fold(e.name)),
                  key=lambda e: (not fold(e.name).startswith(needle), e.name.lower()))
    return [EstablishmentHit(id=e.id, name=e.name) for e in hits[:8]]


@router.get("/establishments/bundle", response_model=BundleOut,
            dependencies=[Depends(ip_limit("bundle", "bundle_per_min_per_ip", 60))])
def bundle(request: Request, x_join_code: str | None = Header(default=None),
           db: Session = Depends(get_db), settings: Settings = Depends(get_settings)):
    est = _establishment_by_code(db, settings, x_join_code)
    return BundleOut(referent_pub=b64e(est.referent_pub), pow_challenge=pow_challenge(settings.server_secret),
                     pow_bits=settings.pow_bits)


@router.post("/cases", status_code=201, response_model=CaseCreatedOut,
             dependencies=[Depends(ip_limit("create-case", "cases_per_hour_per_ip", 3600))])
def create_case(body: CreateCaseIn, request: Request, x_join_code: str | None = Header(default=None),
                db: Session = Depends(get_db), settings: Settings = Depends(get_settings)):
    est = _establishment_by_code(db, settings, x_join_code)
    if not pow_valid(settings.server_secret, body.pow.challenge, body.pow.counter, settings.pow_bits,
                     request.app.state.pow_used):
        raise ProblemError(403)
    if body.envelope.seq != 0 or body.envelope.direction != "e2r":
        raise ProblemError(422)
    if db.get(Case, body.case_id) is not None:
        raise ProblemError(409)
    pinned = est.referent_pub
    if body.referent_pub is not None:
        wanted = b64d(body.referent_pub)
        known = db.execute(select(ReferentKey).where(ReferentKey.establishment_id == est.id,
                                                     ReferentKey.pub == wanted,
                                                     ReferentKey.retired_at.is_(None))).scalar_one_or_none()
        if known is None:
            raise ProblemError(409)  # clé retournée entre-temps : l'application redemande le « bundle »
        pinned = wanted
    moment = clock.round_to_hour(clock.now())
    case = Case(id=body.case_id, establishment_id=est.id,
                lookup_hash=sha256_hex(b64d(body.lookup_token)), client_pub=b64d(body.client_pub), referent_pub=pinned,
                status=Status.NEW.value, created_at=moment, updated_at=moment)
    db.add(case)
    db.flush()
    add_envelope(db, case, body.envelope, "e2r", settings)
    db.commit()
    return CaseCreatedOut(case_id=case.id)


@router.get("/cases/{case_id}/messages", response_model=StudentMessagesOut)
def list_messages(after: int = -1, case: Case = Depends(student_case), db: Session = Depends(get_db)):
    if after < -1 or after > 1_000_000:
        raise ProblemError(422)
    rows = db.execute(select(Envelope).where(Envelope.case_id == case.id, Envelope.seq > after)
                      .order_by(Envelope.seq).limit(200)).scalars()
    return StudentMessagesOut(status=case.status, referent_pub=b64e(case.referent_pub) if case.referent_pub else None,
                              envelopes=[envelope_out(e) for e in rows])


@router.post("/cases/{case_id}/messages", status_code=201, response_model=EnvelopeOut)
def post_message(body: EnvelopeIn, case: Case = Depends(student_case), db: Session = Depends(get_db),
                 settings: Settings = Depends(get_settings)):
    if not accepts_messages(Status(case.status)) or key_retired(db, case):
        raise ProblemError(409)
    row = add_envelope(db, case, body, "e2r", settings)
    if case.status == Status.AWAITING_STUDENT.value:
        case.status = Status.IN_REVIEW.value  # la réponse de l'élève relance l'instruction
    db.commit()
    return envelope_out(row)


@router.post("/cases/{case_id}/attachments", status_code=201, response_model=BlobCreatedOut)
async def upload_attachment(request: Request, case: Case = Depends(student_case),
                            db: Session = Depends(get_db), settings: Settings = Depends(get_settings)):
    if request.headers.get("content-type", "").split(";")[0].strip() != "application/octet-stream":
        raise ProblemError(415)
    if not accepts_messages(Status(case.status)):
        raise ProblemError(409)
    blob_id = new_uuid()
    path = blob_path(settings, blob_id)
    size = 0
    try:
        with open(path, "wb") as fh:
            async for chunk in request.stream():
                size += len(chunk)
                if size > settings.max_blob_bytes or case.stored_bytes + size > settings.case_quota_bytes:
                    raise ProblemError(413)
                fh.write(chunk)
        if size == 0:
            raise ProblemError(422)
        try:
            os.chmod(path, 0o640)
        except OSError:
            pass
        db.add(Blob(id=blob_id, case_id=case.id, size=size))
        case.stored_bytes += size
        db.commit()
    except BaseException:
        path.unlink(missing_ok=True)
        db.rollback()
        raise
    return BlobCreatedOut(blob_id=blob_id)


@router.get("/cases/{case_id}/attachments/{blob_id}")
def download_attachment(blob_id: str, case: Case = Depends(student_case), db: Session = Depends(get_db),
                        settings: Settings = Depends(get_settings)):
    blob = db.get(Blob, blob_id) if is_uuid4(blob_id) else None
    if blob is None or blob.case_id != case.id:
        raise not_found()
    path = blob_path(settings, blob.id)
    if not path.is_file():
        raise not_found()
    return Response(content=path.read_bytes(), media_type="application/octet-stream")


@router.delete("/cases/{case_id}", status_code=204)
def delete_case(case: Case = Depends(student_case), db: Session = Depends(get_db),
                settings: Settings = Depends(get_settings)):
    purge_case(db, settings, case)
    db.commit()
    return Response(status_code=204)
