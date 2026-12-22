import hashlib

import pyotp
import pytest

from app import security
from app.security import (b64d, b64e, decode_jwt, encode_jwt, password_ok, pow_challenge, pow_valid,
                          verify_password, hash_password, verify_totp)


def test_password_policy():
    assert not password_ok("court")
    assert not password_ok("aaaaaaaaaaaaaaaa")
    assert not password_ok("password1234")
    assert password_ok("Une-phrase-assez-longue-1")


def test_password_hash_is_argon2id_and_verifies():
    h = hash_password("Une-phrase-assez-longue-1")
    assert h.startswith("$argon2id$")
    assert verify_password(h, "Une-phrase-assez-longue-1")
    assert not verify_password(h, "autre")
    assert not verify_password(None, "Une-phrase-assez-longue-1")  # compte absent


def test_totp_window_and_replay():
    secret = pyotp.random_base32()
    t = 1_800_000_000.0
    code = pyotp.TOTP(secret).at(t)
    step = verify_totp(secret, code, 0, at=t)
    assert step == int(t // 30)
    assert verify_totp(secret, code, step, at=t) is None  # rejeu
    assert verify_totp(secret, pyotp.TOTP(secret).at(t + 30), step, at=t) is not None  # fenêtre +1
    assert verify_totp(secret, pyotp.TOTP(secret).at(t + 300), 0, at=t) is None  # trop loin
    assert verify_totp(secret, "abcdef", 0, at=t) is None


def test_jwt_roundtrip_and_audience_isolation():
    token = encode_jwt("k" * 40, issuer="i", audience="referent", subject="u", ttl_s=60)
    assert decode_jwt("k" * 40, token, issuer="i", audience="referent")["sub"] == "u"
    assert decode_jwt("k" * 40, token, issuer="i", audience="admin") is None
    assert decode_jwt("autre" * 10, token, issuer="i", audience="referent") is None
    assert decode_jwt("k" * 40, token, issuer="autre", audience="referent") is None


def test_jwt_alg_none_and_expired_rejected():
    import jwt
    forged = jwt.encode({"iss": "i", "aud": "admin", "sub": "x", "iat": 1, "exp": 9999999999, "jti": "1"},
                        key=None, algorithm="none")
    assert decode_jwt("k" * 40, forged, issuer="i", audience="admin") is None
    expired = encode_jwt("k" * 40, issuer="i", audience="admin", subject="u", ttl_s=-10)
    assert decode_jwt("k" * 40, expired, issuer="i", audience="admin") is None


def test_b64_strict():
    assert b64d(b64e(b"\x01" * 32), 32) == b"\x01" * 32
    for bad in ("***", "AAAA AAAA", "a=b="):
        with pytest.raises(ValueError):
            b64d(bad)
    with pytest.raises(ValueError):
        b64d(b64e(b"\x01" * 31), 32)


def test_pow_valid_once_only_and_signed():
    used: dict = {}
    ch = pow_challenge("s" * 40)
    counter = 0
    while int.from_bytes(hashlib.sha256(f"{ch}:{counter}".encode()).digest(), "big") >> 248:
        counter += 1
    assert pow_valid("s" * 40, ch, counter, 8, used)
    assert not pow_valid("s" * 40, ch, counter, 8, used)  # réutilisation
    forged = ch[:-1] + ("0" if ch[-1] != "0" else "1")
    assert not pow_valid("s" * 40, forged, counter, 8, {})
    assert not pow_valid("autre" * 8, ch, counter, 8, {})
