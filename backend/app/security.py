"""Briques de sécurité : mots de passe, TOTP, JWT, jetons opaques, hachage d'IP, preuve de travail.
Aucune primitive maison : argon2-cffi, pyotp, PyJWT, hashlib/hmac/secrets de la bibliothèque standard."""
from __future__ import annotations

import base64
import binascii
import hashlib
import hmac
import re
import secrets
import time
import uuid
from datetime import date

import jwt
import pyotp
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError

_ph = PasswordHasher()  # Argon2id par défaut
DUMMY_HASH = _ph.hash("dummy-password-for-timing")

_COMMON = {"password1234", "motdepasse123", "123456789012", "azertyuiop12", "qwertyuiop12",
           "administrator", "changeme1234", "welcome12345", "passwordpassword"}


def password_ok(password: str) -> bool:
    return len(password) >= 12 and len(password) <= 256 and password.lower() not in _COMMON \
        and len(set(password)) >= 5


def hash_password(password: str) -> str:
    return _ph.hash(password)


def verify_password(stored: str | None, password: str) -> bool:
    """Temps comparable que le compte existe ou non (hash factice)."""
    try:
        return _ph.verify(stored or DUMMY_HASH, password) and stored is not None
    except (VerificationError, InvalidHashError):
        return False


def sha256_hex(data: bytes | str) -> str:
    if isinstance(data, str):
        data = data.encode()
    return hashlib.sha256(data).hexdigest()


def new_opaque_token() -> str:
    return secrets.token_urlsafe(32)  # 256 bits


def new_uuid() -> str:
    return str(uuid.uuid4())


_UUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")


def is_uuid4(value: str) -> bool:
    return bool(_UUID_RE.match(value))


_B64_RE = re.compile(r"^[A-Za-z0-9_-]*={0,2}$")


def b64d(value: str, length: int | None = None) -> bytes:
    if not _B64_RE.match(value):
        raise ValueError("base64")
    try:
        raw = base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))
    except (binascii.Error, ValueError) as exc:
        raise ValueError("base64") from exc
    if length is not None and len(raw) != length:
        raise ValueError("longueur")
    return raw


def b64e(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


# --- TOTP (RFC 6238) ---------------------------------------------------------------

def new_totp_secret() -> str:
    return pyotp.random_base32()


def totp_uri(secret: str, email: str) -> str:
    return pyotp.TOTP(secret).provisioning_uri(name=email, issuer_name="Sentinelle")


def _totp_time() -> float:
    return time.time()


def verify_totp(secret: str, code: str, last_step: int, at: float | None = None) -> int | None:
    """Fenêtre ±1 pas, anti-rejeu : le pas accepté doit dépasser le dernier pas utilisé."""
    if not re.fullmatch(r"\d{6}", code):
        return None
    now = _totp_time() if at is None else at
    totp = pyotp.TOTP(secret)
    for offset in (-1, 0, 1):
        moment = now + 30 * offset
        step = int(moment // 30)
        if step > last_step and hmac.compare_digest(totp.at(moment), code):
            return step
    return None


# --- JWT ---------------------------------------------------------------------------

def encode_jwt(secret: str, *, issuer: str, audience: str, subject: str, ttl_s: int,
               extra: dict | None = None) -> str:
    now = int(time.time())
    claims = {"iss": issuer, "aud": audience, "sub": subject, "iat": now, "exp": now + ttl_s,
              "jti": secrets.token_hex(8), **(extra or {})}
    return jwt.encode(claims, secret, algorithm="HS256")


def decode_jwt(secret: str, token: str, *, issuer: str, audience: str) -> dict | None:
    try:
        return jwt.decode(token, secret, algorithms=["HS256"], audience=audience, issuer=issuer,
                          options={"require": ["exp", "iat", "iss", "aud", "sub", "jti"]})
    except jwt.PyJWTError:
        return None


# --- IP éphémère -------------------------------------------------------------------

def ip_key(server_secret: str, ip: str) -> str:
    """Haché avec un sel qui change chaque jour : jamais l'IP, jamais stocké durablement."""
    salt = f"{server_secret}:{date.today().isoformat()}"
    return hmac.new(salt.encode(), ip.encode(), hashlib.sha256).hexdigest()[:24]


# --- Preuve de travail (hashcash) --------------------------------------------------

def _leading_zero_bits(digest: bytes) -> int:
    value = int.from_bytes(digest, "big")
    return len(digest) * 8 - value.bit_length()


def pow_challenge(server_secret: str, ttl_s: int = 600) -> str:
    payload = f"{int(time.time()) + ttl_s}.{secrets.token_hex(8)}"
    sig = hmac.new(server_secret.encode(), payload.encode(), hashlib.sha256).hexdigest()[:20]
    return f"{payload}.{sig}"


def pow_valid(server_secret: str, challenge: str, counter: int, bits: int,
              used: dict[str, int]) -> bool:
    parts = challenge.split(".")
    if len(parts) != 3 or not parts[0].isdigit():
        return False
    payload = f"{parts[0]}.{parts[1]}"
    expected = hmac.new(server_secret.encode(), payload.encode(), hashlib.sha256).hexdigest()[:20]
    if not hmac.compare_digest(expected, parts[2]):
        return False
    expiry = int(parts[0])
    now = int(time.time())
    if expiry < now:
        return False
    for key in [k for k, v in used.items() if v < now]:
        del used[key]
    if challenge in used:
        return False  # chaque défi ne sert qu'une fois
    digest = hashlib.sha256(f"{challenge}:{counter}".encode()).digest()
    if _leading_zero_bits(digest) < bits:
        return False
    used[challenge] = expiry
    return True
