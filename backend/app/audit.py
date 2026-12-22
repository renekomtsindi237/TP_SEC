"""Journal d'audit chaîné : hash_n = SHA-256(hash_{n-1} || entrée_n). Aucun contenu de dossier."""
from __future__ import annotations

import json

from sqlalchemy import select
from sqlalchemy.orm import Session

from . import clock
from .models import AuditEntry
from .security import sha256_hex

GENESIS = "0" * 64


def _digest(prev: str, at, actor: str, action: str, target: str) -> str:
    entry = json.dumps([at.isoformat(), actor, action, target], separators=(",", ":"))
    return sha256_hex(prev + entry)


def record(db: Session, actor: str, action: str, target: str = "-") -> None:
    """Écrit dans la même transaction que l'action : si l'audit échoue, l'action est annulée."""
    last = db.execute(select(AuditEntry).order_by(AuditEntry.id.desc()).limit(1)).scalar_one_or_none()
    prev = last.hash if last else GENESIS
    at = clock.now()
    db.add(AuditEntry(at=at, actor=actor, action=action, target=target, prev_hash=prev,
                      hash=_digest(prev, at, actor, action, target)))
    db.flush()


def verify_chain(db: Session) -> bool:
    prev = GENESIS
    for e in db.execute(select(AuditEntry).order_by(AuditEntry.id)).scalars():
        if e.prev_hash != prev or e.hash != _digest(prev, e.at, e.actor, e.action, e.target):
            return False
        prev = e.hash
    return True
