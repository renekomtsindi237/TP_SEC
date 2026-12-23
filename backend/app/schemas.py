"""Schémas d'entrée stricts (extra=forbid) et schémas de sortie dédiés.
Les schémas admin ne contiennent AUCUN champ de contenu : la garantie est dans le type."""
from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, ConfigDict
from pydantic import Field, field_validator

from .security import b64d, is_uuid4

_EMAIL = r"^[A-Za-z0-9._%+\-]{1,64}@[A-Za-z0-9.\-]{1,190}\.[A-Za-z]{2,24}$"


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)


class EnvelopeIn(Strict):
    version: int = Field(ge=1, le=1)
    direction: Literal["e2r", "r2e"]
    seq: int = Field(ge=0, le=1_000_000)
    nonce: str = Field(min_length=1, max_length=64)
    ciphertext: str = Field(min_length=1, max_length=60_000)

    @field_validator("nonce")
    @classmethod
    def _nonce(cls, v: str) -> str:
        b64d(v, 24)  # XChaCha20 : 24 octets
        return v

    @field_validator("ciphertext")
    @classmethod
    def _ct(cls, v: str) -> str:
        if len(b64d(v)) < 16:  # au moins le tag d'authentification
            raise ValueError("trop court")
        return v


class EnvelopeOut(BaseModel):
    seq: int
    direction: str
    version: int
    nonce: str
    ciphertext: str
    created_at: str


class PowIn(Strict):
    challenge: str = Field(max_length=128)
    counter: int = Field(ge=0, le=2**48)


class CreateCaseIn(Strict):
    case_id: str
    lookup_token: str = Field(max_length=64)
    client_pub: str = Field(max_length=64)
    referent_pub: str | None = Field(default=None, max_length=64)  # clé du référent utilisée (époque), sinon la courante
    envelope: EnvelopeIn
    pow: PowIn

    @field_validator("case_id")
    @classmethod
    def _id(cls, v: str) -> str:
        if not is_uuid4(v):
            raise ValueError("uuid")
        return v

    @field_validator("lookup_token", "client_pub")
    @classmethod
    def _b32(cls, v: str) -> str:
        b64d(v, 32)
        return v

    @field_validator("referent_pub")
    @classmethod
    def _rpub(cls, v: str | None) -> str | None:
        if v is not None:
            b64d(v, 32)
        return v


class EstablishmentHit(BaseModel):
    id: str
    name: str


class BundleOut(BaseModel):
    referent_pub: str
    pow_challenge: str
    pow_bits: int


class CaseCreatedOut(BaseModel):
    case_id: str


class StudentMessagesOut(BaseModel):
    status: str
    referent_pub: str | None = None
    envelopes: list[EnvelopeOut]


class BlobCreatedOut(BaseModel):
    blob_id: str


# --- Personnel -----------------------------------------------------------------------

class LoginIn(Strict):
    email: str = Field(pattern=_EMAIL, max_length=254)
    password: str = Field(min_length=1, max_length=256)


class MfaChallengeOut(BaseModel):
    mfa_token: str


class MfaIn(Strict):
    mfa_token: str = Field(max_length=2048)
    code: str = Field(min_length=6, max_length=6)


class TokensOut(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "Bearer"
    expires_in: int


class RefreshIn(Strict):
    refresh_token: str = Field(max_length=128)


class ActivationIn(Strict):
    invitation_token: str = Field(max_length=128)
    password: str = Field(min_length=1, max_length=256)
    referent_pub: str = Field(max_length=64)

    @field_validator("referent_pub")
    @classmethod
    def _pub(cls, v: str) -> str:
        b64d(v, 32)
        return v


class ActivationOut(BaseModel):
    totp_secret: str
    totp_uri: str


class ActivationConfirmIn(Strict):
    invitation_token: str = Field(max_length=128)
    code: str = Field(min_length=6, max_length=6)


class CaseSummaryOut(BaseModel):
    """Métadonnées seulement : aucun contenu."""
    case_id: str
    status: str
    created_at: str
    updated_at: str
    message_count: int


class CaseListOut(BaseModel):
    items: list[CaseSummaryOut]
    next_cursor: str | None


class BlobInfoOut(BaseModel):
    blob_id: str
    size: int


class CaseDetailOut(BaseModel):
    case_id: str
    status: str
    client_pub: str
    referent_pub: str | None = None
    envelopes: list[EnvelopeOut]
    blobs: list[BlobInfoOut]


class StatusIn(Strict):
    status: Literal["in_review", "awaiting_student", "resolved", "closed"]


class StatusOut(BaseModel):
    status: str


# --- Administration (aucun champ de contenu) -------------------------------------------

class EstablishmentCreateIn(Strict):
    name: str = Field(min_length=2, max_length=120)


class EstablishmentUpdateIn(Strict):
    name: str | None = Field(default=None, min_length=2, max_length=120)
    active: bool | None = None


class EstablishmentOut(BaseModel):
    id: str
    name: str
    active: bool
    has_referent_key: bool
    referent_count: int


class EstablishmentCreatedOut(EstablishmentOut):
    join_code: str  # affiché une seule fois


class JoinCodeOut(BaseModel):
    join_code: str


class InviteIn(Strict):
    email: str = Field(pattern=_EMAIL, max_length=254)


class InviteOut(BaseModel):
    referent_id: str
    invitation_token: str  # affiché une seule fois
    expires_at: str


class OkOut(BaseModel):
    ok: bool = True


class StatsOut(BaseModel):
    cases_by_status: dict[str, int]
    cases_by_week: dict[str, int]
    alerts_24h: dict[str, int] = {}  # échecs de connexion / MFA, réutilisation de jeton : de quoi alerter


class AuditEntryOut(BaseModel):
    id: int
    at: str
    actor: str
    action: str
    target: str
    hash: str


class AuditOut(BaseModel):
    chain_valid: bool
    items: list[AuditEntryOut]
    next_cursor: str | None


class KeyRotateIn(Strict):
    new_pub: str = Field(max_length=64)
    code: str = Field(min_length=6, max_length=6)

    @field_validator("new_pub")
    @classmethod
    def _pub(cls, v: str) -> str:
        b64d(v, 32)
        return v


class KeyRetireIn(Strict):
    code: str = Field(min_length=6, max_length=6)


class KeyOut(BaseModel):
    id: str
    pub: str
    created_at: str
    retired_at: str | None
    current: bool
    cases: dict[str, int]


class KeyListOut(BaseModel):
    items: list[KeyOut]
