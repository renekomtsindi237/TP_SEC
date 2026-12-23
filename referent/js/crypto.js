// Chiffrement de l'espace du référent. Même contrat que mobile/lib/core/crypto/cryptography_facade.dart
// et backend/demo_console/referent_crypto.py (docs/16, §2). La clé privée ne quitte jamais ce navigateur.
export const BUCKETS = [512, 2048, 8192, 32768];
const enc = new TextEncoder();
const dec = new TextDecoder("utf-8", { fatal: true });

export class VerificationError extends Error {}

export function b64e(u8) {
  let s = "";
  for (const b of u8) s += String.fromCharCode(b);
  return btoa(s).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}
export function b64d(text) {
  const t = text.replaceAll("-", "+").replaceAll("_", "/");
  const s = atob(t + "=".repeat((4 - (t.length % 4)) % 4));
  return Uint8Array.from(s, (c) => c.charCodeAt(0));
}
export const hex = (u8) => [...u8].map((b) => b.toString(16).padStart(2, "0")).join("");
export const unhex = (h) => Uint8Array.from(h.match(/../g) ?? [], (x) => parseInt(x, 16));

async function hkdf(secret, salt, info) {
  const base = await crypto.subtle.importKey("raw", secret, "HKDF", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info: enc.encode(info) }, base, 256);
  return new Uint8Array(bits);
}

const aad = (version, caseId, direction, seq) => enc.encode(`${version}|${caseId}|${direction}|${seq}`);

function unpad(padded) {
  let end = padded.length;
  while (end > 0 && padded[end - 1] === 0) end--;
  if (end === 0 || padded[end - 1] !== 0x80) throw new VerificationError("remplissage invalide");
  return padded.slice(0, end - 1);
}

export function makeCrypto(sodium) {
  const AEAD_DEC = sodium.crypto_aead_xchacha20poly1305_ietf_decrypt;
  const AEAD_ENC = sodium.crypto_aead_xchacha20poly1305_ietf_encrypt;

  const open = (key, nonce, ct, ad) => {
    try {
      return AEAD_DEC(null, ct, ad, nonce, key);
    } catch {
      throw new VerificationError("authentification");
    }
  };

  return {
    generateKeypair() {
      const kp = sodium.crypto_box_keypair(); // paire X25519
      return { secretKey: kp.privateKey, publicKey: kp.publicKey };
    },
    publicFromSecret: (secret) => sodium.crypto_scalarmult_base(secret),
    // BLAKE2b-256 de la clé publique, 16 premiers octets, hexadécimal majuscule par groupes de 4.
    fingerprint(pub) {
      const h = hex(sodium.crypto_generichash(32, pub).slice(0, 16)).toUpperCase();
      return h.match(/.{4}/g).join(" ");
    },
    async sessionKeys(secret, clientPub, caseId) {
      const shared = sodium.crypto_scalarmult(secret, clientPub);
      const salt = enc.encode(caseId);
      const [e2r, r2e] = await Promise.all([hkdf(shared, salt, "sentinelle/v1/session-e2r"), hkdf(shared, salt, "sentinelle/v1/session-r2e")]);
      sodium.memzero(shared);
      return { e2r, r2e };
    },
    openEnvelope(key, caseId, env, expectedSeq) {
      if (env.seq !== expectedSeq) throw new VerificationError("séquence");
      const clear = open(key, b64d(env.nonce), b64d(env.ciphertext), aad(env.version, caseId, env.direction, env.seq));
      return unpad(clear);
    },
    sealEnvelope(key, caseId, direction, seq, plaintext) {
      const bucket = BUCKETS.find((b) => b >= plaintext.length + 1);
      if (!bucket) throw new RangeError("message trop long");
      const padded = new Uint8Array(bucket);
      padded.set(plaintext);
      padded[plaintext.length] = 0x80;
      const nonce = sodium.randombytes_buf(24);
      const ct = AEAD_ENC(padded, aad(1, caseId, direction, seq), null, nonce, key);
      return { version: 1, direction, seq, nonce: b64e(nonce), ciphertext: b64e(ct) };
    },
    openAttachment(fileKey, caseId, blob) {
      if (blob.length < 20 || blob[0] !== 1) throw new VerificationError("format");
      const prefix = blob.slice(1, 20);
      const view = new DataView(blob.buffer, blob.byteOffset, blob.byteLength);
      const frames = [];
      let pos = 20;
      while (pos < blob.length) {
        if (pos + 4 > blob.length) throw new VerificationError("coupure");
        const n = view.getUint32(pos);
        pos += 4;
        if (n < 16 || pos + n > blob.length) throw new VerificationError("coupure");
        frames.push(blob.slice(pos, pos + n));
        pos += n;
      }
      if (!frames.length) throw new VerificationError("vide");
      const parts = frames.map((frame, i) => {
        const last = i === frames.length - 1 ? 1 : 0;
        const nonce = new Uint8Array(24);
        nonce.set(prefix);
        nonce[19] = last;
        new DataView(nonce.buffer).setUint32(20, i);
        return open(fileKey, nonce, frame, enc.encode(`1|att|${caseId}|${i}|${last}`));
      });
      const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
      let o = 0;
      for (const p of parts) { out.set(p, o); o += p.length; }
      return out;
    },
    wipe: (u8) => sodium.memzero(u8),
  };
}

export function decodePayload(bytes) {
  const p = JSON.parse(dec.decode(bytes));
  if (p?.v !== 1) throw new VerificationError("version");
  return p;
}

// --- Fichier de clé : la clé privée n'est stockée que chiffrée par une phrase secrète -------------------
const ITER = 600_000;
async function wrapKeyFrom(pass, salt, iter, usage) {
  const base = await crypto.subtle.importKey("raw", enc.encode(pass.normalize("NFKC")), "PBKDF2", false, ["deriveKey"]);
  return crypto.subtle.deriveKey({ name: "PBKDF2", hash: "SHA-256", salt, iterations: iter }, base,
    { name: "AES-GCM", length: 256 }, false, usage);
}
export async function wrapSecretKey(secret, pub, pass) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await wrapKeyFrom(pass, salt, ITER, ["encrypt"]);
  const ct = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: pub }, key, secret);
  return { v: 1, kdf: "PBKDF2-SHA256", iter: ITER, salt: b64e(salt), iv: b64e(iv), pub: b64e(pub), ct: b64e(new Uint8Array(ct)) };
}
export async function unwrapSecretKey(file, pass) {
  if (file?.v !== 1 || file.kdf !== "PBKDF2-SHA256" || !(file.iter >= 100_000 && file.iter <= 5_000_000)) throw new VerificationError("fichier de clé");
  const key = await wrapKeyFrom(pass, b64d(file.salt), file.iter, ["decrypt"]);
  try {
    const clear = await crypto.subtle.decrypt({ name: "AES-GCM", iv: b64d(file.iv), additionalData: b64d(file.pub) }, key, b64d(file.ct));
    return new Uint8Array(clear);
  } catch {
    throw new VerificationError("phrase secrète incorrecte");
  }
}

// --- Trousseau : une clé du référent par « époque » (rotation). Chaque clé est chiffrée par la même phrase secrète.
export function keyFiles(parsed) {
  // accepte un ancien fichier (une clé, v1) ou un trousseau (v2) ; renvoie toujours une liste de fichiers v1
  if (parsed?.v === 1) return [parsed];
  if (parsed?.v === 2 && Array.isArray(parsed.keys) && parsed.keys.length >= 1 && parsed.keys.length <= 50) return parsed.keys;
  throw new VerificationError("fichier de clé");
}
export async function unwrapRing(files, pass) {
  const ring = new Map();
  for (const f of files) {
    const secret = await unwrapSecretKey(f, pass);
    ring.set(b64e(b64d(f.pub)), secret);
  }
  return ring; // pub (base64url) -> clé secrète
}
