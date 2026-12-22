"""Chiffrement côté référent, compatible avec l'application (mobile/lib/core/crypto/cryptography_facade.dart).
Primitives : libsodium (PyNaCl) pour X25519 et XChaCha20-Poly1305, `cryptography` pour HKDF-SHA256."""
from __future__ import annotations

import base64
import os
import struct

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from nacl.bindings import (crypto_aead_xchacha20poly1305_ietf_decrypt as _dec,
                           crypto_aead_xchacha20poly1305_ietf_encrypt as _enc,
                           crypto_scalarmult, crypto_scalarmult_base)
from nacl.exceptions import CryptoError

BUCKETS = (512, 2048, 8192, 32768)
TAG = 16


class VerificationError(Exception):
    pass


def b64e(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def b64d(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def public_key(secret: bytes) -> bytes:
    return crypto_scalarmult_base(secret)


def session_keys(referent_secret: bytes, client_pub: bytes, case_id: str) -> tuple[bytes, bytes]:
    shared = crypto_scalarmult(referent_secret, client_pub)

    def derive(info: str) -> bytes:
        return HKDF(algorithm=hashes.SHA256(), length=32, salt=case_id.encode(), info=info.encode()).derive(shared)

    return derive("sentinelle/v1/session-e2r"), derive("sentinelle/v1/session-r2e")


def _aad(version: int, case_id: str, direction: str, seq: int) -> bytes:
    return f"{version}|{case_id}|{direction}|{seq}".encode()


def _unpad(padded: bytes) -> bytes:
    stripped = padded.rstrip(b"\x00")
    if not stripped.endswith(b"\x80"):
        raise VerificationError("remplissage invalide")
    return stripped[:-1]


def open_envelope(key: bytes, case_id: str, env: dict, expected_seq: int) -> bytes:
    if env["seq"] != expected_seq:
        raise VerificationError("séquence")
    try:
        clear = _dec(b64d(env["ciphertext"]), _aad(env["version"], case_id, env["direction"], env["seq"]),
                     b64d(env["nonce"]), key)
    except CryptoError as exc:
        raise VerificationError("authentification") from exc
    return _unpad(clear)


def seal_envelope(key: bytes, case_id: str, direction: str, seq: int, plaintext: bytes) -> dict:
    bucket = next((b for b in BUCKETS if b >= len(plaintext) + 1), None)
    if bucket is None:
        raise ValueError("message trop long")
    padded = plaintext + b"\x80" + b"\x00" * (bucket - len(plaintext) - 1)
    nonce = os.urandom(24)
    ct = _enc(padded, _aad(1, case_id, direction, seq), nonce, key)
    return {"version": 1, "direction": direction, "seq": seq, "nonce": b64e(nonce), "ciphertext": b64e(ct)}


def open_attachment(file_key: bytes, case_id: str, blob: bytes) -> bytes:
    if len(blob) < 20 or blob[0] != 1:
        raise VerificationError("format")
    prefix, pos, frames = blob[1:20], 20, []
    while pos < len(blob):
        if pos + 4 > len(blob):
            raise VerificationError("coupure")
        (n,) = struct.unpack(">I", blob[pos:pos + 4])
        pos += 4
        if n < TAG or pos + n > len(blob):
            raise VerificationError("coupure")
        frames.append(blob[pos:pos + n])
        pos += n
    if not frames:
        raise VerificationError("vide")
    out = bytearray()
    for i, frame in enumerate(frames):
        last = i == len(frames) - 1
        nonce = prefix + bytes([1 if last else 0]) + struct.pack(">I", i)
        try:
            out += _dec(frame, f"1|att|{case_id}|{i}|{1 if last else 0}".encode(), nonce, file_key)
        except CryptoError as exc:
            raise VerificationError("authentification du bloc") from exc
    return bytes(out)


def seal_attachment(file_key: bytes, case_id: str, data: bytes, chunk: int = 65536) -> bytes:
    prefix = os.urandom(19)
    parts = [data[i:i + chunk] for i in range(0, len(data), chunk)] or [b""]
    out = bytearray([1]) + prefix
    for i, part in enumerate(parts):
        last = i == len(parts) - 1
        nonce = prefix + bytes([1 if last else 0]) + struct.pack(">I", i)
        frame = _enc(part, f"1|att|{case_id}|{i}|{1 if last else 0}".encode(), nonce, file_key)
        out += struct.pack(">I", len(frame)) + frame
    return bytes(out)
