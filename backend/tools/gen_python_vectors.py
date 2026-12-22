"""Génère backend/tests/vectors/python_vectors.json : réponse et pièce jointe chiffrées par la console du
référent (libsodium), à destination du test Dart d'interopérabilité. Lit dart_vectors.json."""
import json
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from demo_console import referent_crypto as rc  # noqa: E402

root = os.path.join(os.path.dirname(__file__), "..", "tests", "vectors")
d = json.load(open(os.path.join(root, "dart_vectors.json"), encoding="utf-8"))
secret = bytes.fromhex(d["referent_secret_hex"])
_, k_r2e = rc.session_keys(secret, bytes.fromhex(d["client_public_hex"]), d["case_id"])
plain = '{"v":1,"t":"text","body":"Réponse du référent ✔"}'
reply = rc.seal_envelope(k_r2e, d["case_id"], "r2e", 1, plain.encode())
reply["plaintext"] = plain
data = bytes((i * 13) % 256 for i in range(150))
key = os.urandom(32)
out = {"receipt_hex": d["receipt_hex"], "referent_secret_hex": d["referent_secret_hex"],
       "referent_public_hex": rc.public_key(secret).hex(), "case_id": d["case_id"], "reply": reply,
       "attachment": {"file_key_hex": key.hex(), "blob_b64": rc.b64e(rc.seal_attachment(key, d["case_id"], data, 64)),
                      "plain_hex": data.hex()}}
json.dump(out, open(os.path.join(root, "python_vectors.json"), "w", encoding="utf-8"), indent=1)
print("python_vectors.json écrit")
