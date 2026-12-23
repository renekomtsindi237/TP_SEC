"""Accès aux données avec portée obligatoire (anti-IDOR) et opérations communes."""
from __future__ import annotations

import base64
import os
import re
import secrets
import unicodedata
from pathlib import Path

from sqlalchemy import delete, func, select
from sqlalchemy.orm import Session

from . import clock
from .config import Settings
from .errors import ProblemError
from .models import Blob, Case, Envelope, ReferentKey
from .schemas import EnvelopeIn, EnvelopeOut
from .security import b64d, b64e, is_uuid4, sha256_hex

_WORDS_PATH = Path(__file__).with_name("wordlist_fr.txt")
WORDS: tuple[str, ...] = tuple(w for w in _WORDS_PATH.read_text(encoding="ascii").split() if w)
assert len(WORDS) == 2048 and len({w[:4] for w in WORDS}) == 2048, "liste de mots invalide"

JOIN_WORDS = 4  # 4 mots de 11 bits = 44 bits ; les essais répétés sont limités par IP (429)
_LEGACY = re.compile(r"[A-Z2-9]{10}")


def new_join_code() -> str:
    """Code d'établissement : quatre mots courants (ex. `pomme-lune-train-sable`), faciles à retenir et à taper."""
    return "-".join(secrets.choice(WORDS) for _ in range(JOIN_WORDS))


def fold(text: str) -> str:
    """Minuscules, sans accents (œ → oe) : même règle que la liste de mots et que l'application."""
    text = text.replace("œ", "oe").replace("Œ", "OE").replace("æ", "ae").replace("Æ", "AE")
    return "".join(c for c in unicodedata.normalize("NFD", text) if not unicodedata.combining(c)).lower()


def normalize_join_code(code: str) -> str:
    """Forme canonique d'un code saisi. Tolère majuscules, espaces, tirets et accents.

    - ancien code de 10 caractères (A-Z, 2-9) : en majuscules, sans séparateur ;
    - code en mots : les 4 premières lettres de chaque mot, séparées par « - » (la liste garantit
      qu'elles identifient le mot), donc `Pomme Lune train-sable` et `pomm lune trai sabl` sont équivalents.
    """
    compact = re.sub(r"[\s\-_.]+", "", code).upper()
    if _LEGACY.fullmatch(compact):
        return compact
    return "-".join(t[:4] for t in re.findall(r"[a-z]+", fold(code)))


def join_code_hash(server_secret: str, code: str) -> str:
    return sha256_hex(f"{server_secret}:join:{normalize_join_code(code)}")


class CaseRepository:
    """Le constructeur EXIGE l'établissement : impossible d'écrire une requête sans portée."""

    def __init__(self, db: Session, establishment_id: str) -> None:
        if not establishment_id:
            raise ValueError("portée obligatoire")
        self.db = db
        self.est = establishment_id

    def get(self, case_id: str) -> Case | None:
        if not is_uuid4(case_id):
            return None
        return self.db.execute(select(Case).where(Case.id == case_id,
                                                  Case.establishment_id == self.est)).scalar_one_or_none()

    def page(self, status: str | None, cursor: tuple[str, str] | None, limit: int) -> list[Case]:
        stmt = select(Case).where(Case.establishment_id == self.est)
        if status:
            stmt = stmt.where(Case.status == status)
        if cursor:
            from datetime import datetime
            at = datetime.fromisoformat(cursor[0])
            stmt = stmt.where((Case.created_at > at) | ((Case.created_at == at) & (Case.id > cursor[1])))
        return list(self.db.execute(stmt.order_by(Case.created_at, Case.id).limit(limit)).scalars())


def encode_cursor(*parts: str) -> str:
    return base64.urlsafe_b64encode("|".join(parts).encode()).decode().rstrip("=")


def decode_cursor(value: str, n: int) -> tuple[str, ...]:
    try:
        raw = base64.urlsafe_b64decode(value + "=" * (-len(value) % 4)).decode()
        parts = tuple(raw.split("|"))
        if len(parts) != n:
            raise ValueError
        return parts
    except Exception as exc:  # noqa: BLE001 - entrée non fiable, refus générique
        raise ProblemError(422) from exc


def envelope_out(e: Envelope) -> EnvelopeOut:
    return EnvelopeOut(seq=e.seq, direction=e.direction, version=e.version, nonce=b64e(e.nonce),
                       ciphertext=b64e(e.ciphertext), created_at=e.created_at.isoformat() + "Z")


def next_seq(db: Session, case_id: str) -> int:
    top = db.execute(select(func.max(Envelope.seq)).where(Envelope.case_id == case_id)).scalar()
    return 0 if top is None else top + 1


def add_envelope(db: Session, case: Case, env: EnvelopeIn, direction: str,
                 settings: Settings) -> Envelope:
    if env.direction != direction:
        raise ProblemError(422)
    if env.seq != next_seq(db, case.id):
        raise ProblemError(409)
    if env.seq >= settings.max_envelopes_per_case:
        raise ProblemError(413)
    row = Envelope(case_id=case.id, seq=env.seq, direction=direction, version=env.version,
                   nonce=b64d(env.nonce), ciphertext=b64d(env.ciphertext),
                   created_at=clock.round_to_hour(clock.now()))
    db.add(row)
    case.updated_at = clock.round_to_hour(clock.now())
    db.flush()
    return row


def blob_path(settings: Settings, blob_id: str) -> Path:
    """Le nom du fichier est un UUID généré par le serveur ; jamais dérivé d'une entrée."""
    if not is_uuid4(blob_id):
        raise ProblemError(404)
    root = Path(settings.blob_dir).resolve()
    path = (root / blob_id).resolve()
    if path.parent != root:
        raise ProblemError(404)
    return path


def purge_case(db: Session, settings: Settings, case: Case) -> None:
    for blob in db.execute(select(Blob).where(Blob.case_id == case.id)).scalars():
        try:
            blob_path(settings, blob.id).unlink(missing_ok=True)
        except OSError:
            pass
    db.execute(delete(Blob).where(Blob.case_id == case.id))
    db.execute(delete(Envelope).where(Envelope.case_id == case.id))
    db.delete(case)


def key_retired(db: Session, case: Case) -> bool:
    """Vrai si la clé du référent qui protège ce dossier a été détruite (le référent ne peut plus le lire)."""
    if case.referent_pub is None:
        return False
    k = db.execute(select(ReferentKey).where(ReferentKey.establishment_id == case.establishment_id,
                                             ReferentKey.pub == case.referent_pub)).scalar_one_or_none()
    return k is not None and k.retired_at is not None


def ensure_blob_dir(settings: Settings) -> None:
    os.makedirs(settings.blob_dir, exist_ok=True)
    try:
        os.chmod(settings.blob_dir, 0o700)
    except OSError:
        pass
