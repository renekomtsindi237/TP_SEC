"""Interopérabilité : ce que l'application Dart chiffre, la console du référent (libsodium) l'ouvre."""
import json
import os

import pytest

from demo_console import referent_crypto as rc

PATH = os.path.join(os.path.dirname(__file__), "vectors", "dart_vectors.json")
pytestmark = pytest.mark.skipif(not os.path.exists(PATH), reason="vecteurs Dart absents")


@pytest.fixture(scope="module")
def v():
    return json.load(open(PATH, encoding="utf-8"))


def test_public_key_and_session_keys_match(v):
    secret = bytes.fromhex(v["referent_secret_hex"])
    assert rc.public_key(secret).hex() == v["referent_public_hex"]
    e2r, r2e = rc.session_keys(secret, bytes.fromhex(v["client_public_hex"]), v["case_id"])
    assert e2r.hex() == v["key_e2r_hex"] and r2e.hex() == v["key_r2e_hex"]


def test_message_from_dart_opens(v):
    secret = bytes.fromhex(v["referent_secret_hex"])
    e2r, _ = rc.session_keys(secret, bytes.fromhex(v["client_public_hex"]), v["case_id"])
    m = v["message"]
    assert rc.open_envelope(e2r, v["case_id"], m, 0).decode() == m["plaintext"]


def test_tampering_and_wrong_context_rejected(v):
    secret = bytes.fromhex(v["referent_secret_hex"])
    e2r, r2e = rc.session_keys(secret, bytes.fromhex(v["client_public_hex"]), v["case_id"])
    m = dict(v["message"])
    with pytest.raises(rc.VerificationError):
        rc.open_envelope(r2e, v["case_id"], m, 0)  # mauvaise clé (sens opposé)
    with pytest.raises(rc.VerificationError):
        rc.open_envelope(e2r, "autre-dossier", m, 0)  # autre dossier
    with pytest.raises(rc.VerificationError):
        rc.open_envelope(e2r, v["case_id"], m, 1)  # mauvaise séquence
    raw = bytearray(rc.b64d(m["ciphertext"]))
    raw[0] ^= 1
    with pytest.raises(rc.VerificationError):
        rc.open_envelope(e2r, v["case_id"], {**m, "ciphertext": rc.b64e(bytes(raw))}, 0)


def test_attachment_from_dart_opens_and_truncation_rejected(v):
    a = v["attachment"]
    key = bytes.fromhex(a["file_key_hex"])
    blob = rc.b64d(a["blob_b64"])
    assert rc.open_attachment(key, v["case_id"], blob).hex() == a["plain_hex"]
    with pytest.raises(rc.VerificationError):
        rc.open_attachment(key, "autre-dossier", blob)
    with pytest.raises(rc.VerificationError):
        rc.open_attachment(key, v["case_id"], blob[:-30])


def test_python_roundtrip():
    key = os.urandom(32)
    env = rc.seal_envelope(key, "c", "r2e", 3, "é".encode())
    assert rc.open_envelope(key, "c", env, 3).decode() == "é"
    blob = rc.seal_attachment(key, "c", b"x" * 1000, 128)
    assert rc.open_attachment(key, "c", blob) == b"x" * 1000
