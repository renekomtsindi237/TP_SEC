"""MAQUETTE DE COMPORTEMENT, PAS DU CHIFFREMENT RÉEL.

Ce script illustre les cinq refus que le Bloc 1 doit garantir (altération,
contexte modifié, rejeu, troncature, mauvaise clé) avec de simples briques de
la bibliothèque standard. Le chiffrement de flux et le découpage en blocs
ci-dessous sont écrits à la main : ils ne doivent JAMAIS être utilisés dans
l'application ni présentés comme son chiffrement (ADR-002, pas de cryptographie
maison). L'implémentation réelle s'appuie sur libsodium ou sur le repli de
l'ADR-013. Les tests ci-dessous servent de cahier des charges exécutable.
"""
import hashlib
import hmac
import os
import unittest


def derive_subkey(master_key: bytes, context: bytes) -> bytes:
    return hmac.new(master_key, context, hashlib.blake2b).digest()


def build_aad(version: int, case_id: str, direction: str, seq: int) -> bytes:
    return f"{version}|{case_id}|{direction}|{seq}".encode("utf-8")


def encrypt_message(
    key: bytes,
    case_id: str,
    direction: str,
    seq: int,
    plaintext: bytes,
    version: int = 1,
) -> dict:
    nonce = os.urandom(16)
    aad = build_aad(version, case_id, direction, seq)
    stream_key = derive_subkey(key, b"msg-stream|" + nonce)
    keystream = b"".join(
        hashlib.blake2b(stream_key + i.to_bytes(4, "big"), digest_size=32).digest()
        for i in range((len(plaintext) // 32) + 1)
    )[: len(plaintext)]
    ciphertext = bytes(p ^ k for p, k in zip(plaintext, keystream))
    tag = hmac.new(
        derive_subkey(key, b"msg-mac"),
        aad + nonce + ciphertext,
        hashlib.sha256,
    ).digest()
    return {
        "version": version,
        "case_id": case_id,
        "direction": direction,
        "seq": seq,
        "nonce": nonce,
        "ciphertext": ciphertext,
        "tag": tag,
    }


def decrypt_message(key: bytes, envelope: dict, expected_seq: int) -> bytes:
    if envelope["seq"] != expected_seq:
        raise ValueError("Replay or out-of-order sequence rejected")
    aad = build_aad(
        envelope["version"],
        envelope["case_id"],
        envelope["direction"],
        envelope["seq"],
    )
    expected_tag = hmac.new(
        derive_subkey(key, b"msg-mac"),
        aad + envelope["nonce"] + envelope["ciphertext"],
        hashlib.sha256,
    ).digest()
    if not hmac.compare_digest(expected_tag, envelope["tag"]):
        raise ValueError("Authentication failed")
    stream_key = derive_subkey(key, b"msg-stream|" + envelope["nonce"])
    ciphertext = envelope["ciphertext"]
    keystream = b"".join(
        hashlib.blake2b(stream_key + i.to_bytes(4, "big"), digest_size=32).digest()
        for i in range((len(ciphertext) // 32) + 1)
    )[: len(ciphertext)]
    return bytes(c ^ k for c, k in zip(ciphertext, keystream))


def encrypt_chunks(file_key: bytes, data: bytes, chunk_size: int = 16) -> list[dict]:
    chunks = [data[i : i + chunk_size] for i in range(0, len(data), chunk_size)]
    total = len(chunks)
    frames = []
    for idx, part in enumerate(chunks):
        is_last = idx == total - 1
        header = idx.to_bytes(4, "big") + (b"\x01" if is_last else b"\x00")
        mac = hmac.new(file_key, header + part, hashlib.sha256).digest()
        frames.append({"header": header, "data": part, "mac": mac})
    return frames


def decrypt_chunks(file_key: bytes, frames: list[dict]) -> bytes:
    if not frames:
        raise ValueError("Empty attachment")
    out = bytearray()
    for idx, frame in enumerate(frames):
        expected_header = idx.to_bytes(4, "big") + (
            b"\x01" if idx == len(frames) - 1 else b"\x00"
        )
        if frame["header"] != expected_header:
            raise ValueError("Truncated or reordered attachment frames rejected")
        expected_mac = hmac.new(
            file_key, frame["header"] + frame["data"], hashlib.sha256
        ).digest()
        if not hmac.compare_digest(expected_mac, frame["mac"]):
            raise ValueError("Corrupted attachment frame rejected")
        out.extend(frame["data"])
    return bytes(out)


class Bloc1NegativeTests(unittest.TestCase):
    def setUp(self) -> None:
        self.key = os.urandom(32)
        self.other_key = os.urandom(32)

    def test_nominal_roundtrip(self) -> None:
        env = encrypt_message(
            self.key, "CASE-01", "student->referent", 1, b"alerte confidentielle"
        )
        clear = decrypt_message(self.key, env, expected_seq=1)
        self.assertEqual(clear, b"alerte confidentielle")

    def test_modified_message_rejected(self) -> None:
        env = encrypt_message(self.key, "CASE-01", "student->referent", 1, b"bonjour")
        tampered = bytearray(env["ciphertext"])
        tampered[0] ^= 0x01
        env["ciphertext"] = bytes(tampered)
        with self.assertRaises(ValueError):
            decrypt_message(self.key, env, expected_seq=1)

    def test_replayed_message_rejected(self) -> None:
        env = encrypt_message(self.key, "CASE-01", "student->referent", 1, b"bonjour")
        with self.assertRaises(ValueError):
            decrypt_message(self.key, env, expected_seq=2)

    def test_truncated_attachment_rejected(self) -> None:
        file_key = os.urandom(32)
        frames = encrypt_chunks(file_key, b"0123456789ABCDEF0123456789ABCDEF", chunk_size=16)
        truncated = frames[:-1]
        with self.assertRaises(ValueError):
            decrypt_chunks(file_key, truncated)

    def test_wrong_key_rejected(self) -> None:
        env = encrypt_message(self.key, "CASE-01", "student->referent", 1, b"bonjour")
        with self.assertRaises(ValueError):
            decrypt_message(self.other_key, env, expected_seq=1)

    def test_tampered_context_rejected(self) -> None:
        for field, value in (
            ("case_id", "CASE-02"),
            ("direction", "referent->student"),
            ("version", 2),
        ):
            env = encrypt_message(self.key, "CASE-01", "student->referent", 1, b"x")
            env[field] = value
            with self.assertRaises(ValueError, msg=field):
                decrypt_message(self.key, env, expected_seq=1)

    def test_tampered_nonce_rejected(self) -> None:
        env = encrypt_message(self.key, "CASE-01", "student->referent", 1, b"x")
        env["nonce"] = bytes([env["nonce"][0] ^ 1]) + env["nonce"][1:]
        with self.assertRaises(ValueError):
            decrypt_message(self.key, env, expected_seq=1)

    def test_reordered_attachment_rejected(self) -> None:
        file_key = os.urandom(32)
        frames = encrypt_chunks(file_key, b"A" * 16 + b"B" * 16 + b"C" * 16)
        frames[0], frames[1] = frames[1], frames[0]
        with self.assertRaises(ValueError):
            decrypt_chunks(file_key, frames)

    def test_corrupted_attachment_rejected(self) -> None:
        file_key = os.urandom(32)
        frames = encrypt_chunks(file_key, b"A" * 32)
        frames[0]["data"] = bytes([frames[0]["data"][0] ^ 1]) + frames[0]["data"][1:]
        with self.assertRaises(ValueError):
            decrypt_chunks(file_key, frames)

    def test_attachment_wrong_key_rejected(self) -> None:
        frames = encrypt_chunks(os.urandom(32), b"A" * 32)
        with self.assertRaises(ValueError):
            decrypt_chunks(os.urandom(32), frames)

    def test_subkeys_are_domain_separated(self) -> None:
        self.assertNotEqual(
            derive_subkey(self.key, b"msg-mac"),
            derive_subkey(self.key, b"msg-stream|x"),
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
