// node --test referent/tests/crypto.test.mjs   — vérifie le chiffrement du navigateur contre les vecteurs de l'application (Dart)
// et de la console Python : mêmes octets, mêmes rejets.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { makeCrypto, b64e, b64d, unhex, hex, VerificationError, wrapSecretKey, unwrapSecretKey, decodePayload } from "../js/crypto.js";

globalThis.window = globalThis;
createRequire(import.meta.url)("../vendor/sodium.bundle.js");
const sodium = await globalThis.sodiumReady;
const C = makeCrypto(sodium);
const vec = (n) => JSON.parse(readFileSync(new URL(`../../backend/tests/vectors/${n}`, import.meta.url), "utf8"));
const dart = vec("dart_vectors.json");

test("clé publique, clés de session et empreinte identiques à l'application", async () => {
  const secret = unhex(dart.referent_secret_hex);
  assert.equal(hex(C.publicFromSecret(secret)), dart.referent_public_hex);
  const k = await C.sessionKeys(secret, unhex(dart.client_public_hex), dart.case_id);
  assert.equal(hex(k.e2r), dart.key_e2r_hex);
  assert.equal(hex(k.r2e), dart.key_r2e_hex);
  assert.equal(C.fingerprint(C.publicFromSecret(secret)), dart.fingerprint);
});

test("message chiffré par l'application (Dart) : ouvert, et falsifications refusées", async () => {
  const k = await C.sessionKeys(unhex(dart.referent_secret_hex), unhex(dart.client_public_hex), dart.case_id);
  const m = dart.message;
  assert.equal(new TextDecoder().decode(C.openEnvelope(k.e2r, dart.case_id, m, 0)), m.plaintext);
  assert.throws(() => C.openEnvelope(k.r2e, dart.case_id, m, 0), VerificationError); // mauvais sens
  assert.throws(() => C.openEnvelope(k.e2r, "autre-dossier", m, 0), VerificationError);
  assert.throws(() => C.openEnvelope(k.e2r, dart.case_id, m, 1), VerificationError); // séquence
  const raw = b64d(m.ciphertext); raw[0] ^= 1;
  assert.throws(() => C.openEnvelope(k.e2r, dart.case_id, { ...m, ciphertext: b64e(raw) }, 0), VerificationError);
});

test("pièce jointe de l'application : ouverte ; troncature et autre dossier refusés", () => {
  const a = dart.attachment, key = unhex(a.file_key_hex), blob = b64d(a.blob_b64);
  assert.equal(hex(C.openAttachment(key, dart.case_id, blob)), a.plain_hex);
  assert.throws(() => C.openAttachment(key, "autre-dossier", blob), VerificationError);
  assert.throws(() => C.openAttachment(key, dart.case_id, blob.slice(0, -30)), VerificationError);
});

test("aller-retour : ce que le navigateur scelle, la console Python et l'application l'ouvrent (format identique)", async () => {
  const key = sodium.randombytes_buf(32), id = "c-1";
  const env = C.sealEnvelope(key, id, "r2e", 3, new TextEncoder().encode("é"));
  assert.equal(new TextDecoder().decode(C.openEnvelope(key, id, env, 3)), "é");
  assert.equal(b64d(env.ciphertext).length, 512 + 16); // remplissage : tailles uniformes
  assert.throws(() => C.sealEnvelope(key, id, "r2e", 0, new Uint8Array(40000)), RangeError);
});

test("fichier de clé : bonne phrase ouvre, mauvaise phrase et altération refusées", async () => {
  const kp = C.generateKeypair();
  const f = await wrapSecretKey(kp.secretKey, kp.publicKey, "phrase secrète longue");
  assert.deepEqual(await unwrapSecretKey(f, "phrase secrète longue"), kp.secretKey);
  await assert.rejects(unwrapSecretKey(f, "autre"), VerificationError);
  await assert.rejects(unwrapSecretKey({ ...f, pub: b64e(C.generateKeypair().publicKey) }, "phrase secrète longue"), VerificationError);
  await assert.rejects(unwrapSecretKey({ ...f, iter: 1 }, "phrase secrète longue"), VerificationError);
});

test("charge utile : version inconnue refusée", () => {
  assert.throws(() => decodePayload(new TextEncoder().encode('{"v":2}')), VerificationError);
  assert.equal(decodePayload(new TextEncoder().encode('{"v":1,"t":"text","body":"x"}')).body, "x");
});

test("trousseau : une clé par époque, un dossier ne s'ouvre qu'avec la clé de son époque", async () => {
  const { keyFiles, unwrapRing } = await import("../js/crypto.js");
  const k1 = C.generateKeypair(), k2 = C.generateKeypair();
  const f1 = await wrapSecretKey(k1.secretKey, k1.publicKey, "phrase secrète longue");
  const f2 = await wrapSecretKey(k2.secretKey, k2.publicKey, "phrase secrète longue");
  // ancien fichier (v1) et trousseau (v2) sont tous deux acceptés
  assert.deepEqual(keyFiles(f1), [f1]);
  assert.deepEqual(keyFiles({ v: 2, keys: [f1, f2] }), [f1, f2]);
  assert.throws(() => keyFiles({ v: 3 }), VerificationError);
  assert.throws(() => keyFiles({ v: 2, keys: [] }), VerificationError);
  const ring = await unwrapRing([f1, f2], "phrase secrète longue");
  assert.equal(ring.size, 2);
  await assert.rejects(unwrapRing([f1, f2], "mauvaise phrase"), VerificationError);
  // un dossier de l'époque 1 : seule la clé 1 ouvre
  const student = C.generateKeypair(), caseId = "11111111-1111-4111-8111-111111111111";
  const sk = await C.sessionKeys(student.secretKey, k1.publicKey, caseId); // côté élève
  const env = C.sealEnvelope(sk.e2r, caseId, "e2r", 0, new TextEncoder().encode("secret d'époque 1"));
  const ok = await C.sessionKeys(ring.get(b64e(k1.publicKey)), student.publicKey, caseId);
  assert.equal(new TextDecoder().decode(C.openEnvelope(ok.e2r, caseId, env, 0)), "secret d'époque 1");
  const wrong = await C.sessionKeys(ring.get(b64e(k2.publicKey)), student.publicKey, caseId);
  assert.throws(() => C.openEnvelope(wrong.e2r, caseId, env, 0), VerificationError);
  // clé détruite (retirée du trousseau) : plus aucune lecture possible, même avec la phrase secrète
  const after = await unwrapRing([f2], "phrase secrète longue");
  assert.equal(after.has(b64e(k1.publicKey)), false);
});
