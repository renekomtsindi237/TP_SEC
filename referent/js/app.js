// Espace du référent : tout le déchiffrement se fait dans ce navigateur.
// Le serveur ne reçoit que des enveloppes chiffrées et ne voit jamais la clé privée.
import { makeCrypto, b64e, b64d, decodePayload, VerificationError, wrapSecretKey, unwrapSecretKey, keyFiles, unwrapRing } from "./crypto.js";

const $ = (s) => document.querySelector(s);
const enc = new TextEncoder();
const KEY_STORE = "sentinelle.referent.key";      // ancien format : une seule clé
const RING_STORE = "sentinelle.referent.ring";    // trousseau : une clé par époque (rotation)
const IDLE_MS = 5 * 60 * 1000;
const STATUS = { new: "Nouveau", in_review: "En cours", awaiting_student: "En attente de l'élève", resolved: "Résolu", closed: "Clos" };
const NEXT = { new: ["in_review", "closed"], in_review: ["awaiting_student", "resolved", "closed"],
  awaiting_student: ["in_review", "resolved", "closed"], resolved: ["in_review", "closed"], closed: [] };

await window.sodiumReady;
const C = makeCrypto(window.sodium);

const S = { secret: null, pub: null, fp: "", ring: new Map(), access: null, refresh: null, cases: [], all: [], email: "", current: null,
  keys: new Map(), urls: [], poll: null, idle: null, demo: false, pending: null };

// ---------- interface ----------
function show(view) {
  for (const v of ["v-key", "v-login", "v-work"]) $("#" + v).classList.toggle("hidden", v !== view);
  document.body.classList.toggle("work-on", view === "v-work");
  $("#lock").classList.toggle("hidden", !S.secret);
  $("#fp-badge").textContent = S.secret ? S.fp : "";
  $("#est2").textContent = $("#est").textContent.split(" · code")[0];
  const local = (S.email || "").split("@")[0];
  $("#who-name").textContent = local ? local.charAt(0).toUpperCase() + local.slice(1) : "Référent";
  $("#avatar").textContent = (local || "R").slice(0, 2).toUpperCase();
}
let toastTimer;
function toast(text, bad = false) {
  const t = $("#toast");
  t.textContent = text;
  t.classList.toggle("bad", bad);
  t.classList.remove("hidden");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.add("hidden"), 4500);
}
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text !== undefined) e.textContent = text; return e; };
const when = (iso) => new Date(iso).toLocaleString("fr-FR", { day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit" });
const busy = (btn, on) => { if (btn) btn.disabled = on; };

// ---------- réseau ----------
class HttpError extends Error { constructor(status) { super(String(status)); this.status = status; } }
async function raw(path, { method = "GET", body, auth = true, blob = false } = {}) {
  const headers = {};
  if (body !== undefined) headers["content-type"] = "application/json";
  if (auth && S.access) headers.authorization = "Bearer " + S.access;
  const r = await fetch("/v1/referent" + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body), cache: "no-store" });
  if (!r.ok) throw new HttpError(r.status);
  return blob ? new Uint8Array(await r.arrayBuffer()) : r.json();
}
async function api(path, opts = {}) {
  try {
    return await raw(path, opts);
  } catch (e) {
    if (!(e instanceof HttpError) || e.status !== 401 || !S.refresh || opts.auth === false) throw e;
    try {
      const t = await raw("/auth/refresh", { method: "POST", body: { refresh_token: S.refresh }, auth: false });
      S.access = t.access_token; S.refresh = t.refresh_token;
    } catch {
      endSession("Session expirée : reconnectez-vous.");
      throw e;
    }
    return raw(path, opts);
  }
}

// ---------- verrouillage ----------
function resetIdle() {
  clearTimeout(S.idle);
  if (S.secret) S.idle = setTimeout(() => lock("Verrouillé après 5 minutes d'inactivité."), IDLE_MS);
}
for (const ev of ["pointerdown", "keydown", "wheel"]) addEventListener(ev, resetIdle, { passive: true });

function wipeSession() {
  clearInterval(S.poll);
  clearTimeout(S.idle);
  for (const s of S.ring.values()) C.wipe(s);
  S.ring.clear();
  if (S.secret) C.wipe(S.secret);
  for (const k of S.keys.values()) { C.wipe(k.e2r); C.wipe(k.r2e); }
  for (const u of S.urls) URL.revokeObjectURL(u);
  Object.assign(S, { secret: null, pub: null, fp: "", access: null, refresh: null, cases: [], all: [], email: "", current: null, urls: [] });
  S.keys.clear();
  $("#cases").replaceChildren();
  $("#detail").replaceChildren(el("div", "empty", "Choisissez un dossier."));
  $("#est").textContent = "";
  for (const i of document.querySelectorAll("input")) if (i.type !== "file") i.value = "";
}
function endSession(message) {
  const refresh = S.refresh;
  if (refresh) fetch("/v1/referent/auth/logout", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ refresh_token: refresh }) }).catch(() => {});
  wipeSession();
  enterLogin();
  if (message) toast(message);
}
const lock = (message) => endSession(message ?? "Espace verrouillé.");
$("#lock").addEventListener("click", () => lock());
addEventListener("pagehide", () => { if (S.refresh) navigator.sendBeacon?.("/v1/referent/auth/logout", new Blob([JSON.stringify({ refresh_token: S.refresh })], { type: "application/json" })); });

// ---------- étape 1 : la clé ----------
function savedFiles() {
  try { const r = JSON.parse(localStorage.getItem(RING_STORE)); if (r?.v === 2 && Array.isArray(r.keys)) return r.keys; } catch { /* trousseau absent */ }
  try { const k = JSON.parse(localStorage.getItem(KEY_STORE)); return k ? [k] : []; } catch { return []; }
}
function saveFiles(files) { localStorage.setItem(RING_STORE, JSON.stringify({ v: 2, keys: files })); localStorage.removeItem(KEY_STORE); }
function downloadRing(files, name = "trousseau-referent.json") {
  const url = URL.createObjectURL(new Blob([JSON.stringify({ v: 2, keys: files })], { type: "application/json" }));
  const a = el("a"); a.href = url; a.download = name; a.click();
  setTimeout(() => URL.revokeObjectURL(url), 5000);
}
function enterLogin() {
  show("v-login");
  $("#f-login").classList.remove("hidden");
  $("#f-mfa").classList.add("hidden");
  $("#login-err").classList.add("hidden");
  $("#login-email").focus();
}
// postLogin : la clé est demandée APRÈS la connexion (cas courant) ; sinon écran d'activation d'un nouveau compte.
function enterKeyStep(postLogin = false) {
  $("#first .tabs").classList.toggle("hidden", postLogin);
  $("#back-login").classList.toggle("hidden", postLogin);
  $("#key-lead").textContent = postLogin
    ? "Connexion réussie. Déverrouillez ou importez la clé de votre établissement : elle reste sur cet appareil, le serveur ne l'a jamais."
    : "Elle reste sur cet appareil. Le serveur et l'administrateur ne l'ont jamais : sans elle, personne ne peut lire les signalements.";
  const files = savedFiles();
  const saved = files.length ? files[files.length - 1] : null;
  $("#f-unlock").classList.toggle("hidden", !saved);
  $("#first").classList.toggle("hidden", !!saved);
  $("#f-activate").classList.toggle("hidden", postLogin);
  $("#f-activate2").classList.add("hidden");
  $("#f-import").classList.toggle("hidden", !postLogin);
  for (const t of document.querySelectorAll(".tab")) t.classList.toggle("on", t.dataset.tab === "activate");
  if (saved) $("#saved-fp").textContent = C.fingerprint(b64d(saved.pub));
  show("v-key");
}
for (const t of document.querySelectorAll(".tab")) t.addEventListener("click", () => {
  for (const x of document.querySelectorAll(".tab")) x.classList.toggle("on", x === t);
  $("#f-activate").classList.toggle("hidden", t.dataset.tab !== "activate");
  $("#f-activate2").classList.add("hidden");
  $("#f-import").classList.toggle("hidden", t.dataset.tab !== "import");
});
$("#forget").addEventListener("click", () => {
  if (confirm("Supprimer la clé enregistrée sur cet appareil ? Sans copie de sauvegarde, les dossiers deviendront illisibles.")) {
    localStorage.removeItem(KEY_STORE); localStorage.removeItem(RING_STORE);
    enterKeyStep(!!S.access);
  }
});

function adoptKey(secret) {
  const pub = C.publicFromSecret(secret);
  adoptRing(new Map([[b64e(pub), secret]]), pub);
}
function adoptRing(ring, newest) {
  for (const s of S.ring.values()) C.wipe(s);
  S.ring = ring;
  const pubB64 = newest ? b64e(newest) : [...ring.keys()].pop();   // la plus récente est la dernière du trousseau
  S.secret = ring.get(pubB64);
  S.pub = b64d(pubB64);
  S.fp = C.fingerprint(S.pub);
  resetIdle();
  if (S.access) { startWork(); return; }   // déjà connecté : la clé arrivait après la connexion
  enterLogin();
}

$("#f-unlock").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  const btn = ev.submitter;
  busy(btn, true);
  try {
    const ring = await unwrapRing(savedFiles(), $("#unlock-pass").value);
    $("#unlock-pass").value = "";
    adoptRing(ring);
  } catch (e) {
    toast(e instanceof VerificationError ? "Phrase secrète incorrecte." : "Fichier de clé illisible.", true);
  } finally { busy(btn, false); }
});

$("#f-import").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  try {
    const file = $("#imp-file").files[0];
    if (!file || file.size > 65536) throw new VerificationError("fichier");
    const files = keyFiles(JSON.parse(await file.text()));
    const ring = await unwrapRing(files, $("#imp-pass").value);
    saveFiles(files);
    adoptRing(ring);
  } catch {
    toast("Clé non importée : fichier invalide ou phrase secrète incorrecte.", true);
  }
});

$("#f-activate").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  const btn = ev.submitter;
  busy(btn, true);
  try {
    const kp = C.generateKeypair();
    const token = $("#act-token").value.trim();
    const out = await raw("/activation", { method: "POST", auth: false,
      body: { invitation_token: token, password: $("#act-pass").value, referent_pub: b64e(kp.publicKey) } });
    S.pending = { kp, token, keyPass: $("#act-key-pass").value };
    $("#totp-secret").textContent = out.totp_secret;
    $("#totp-uri").href = out.totp_uri;
    $("#new-fp").textContent = C.fingerprint(kp.publicKey);
    $("#f-activate").classList.add("hidden");
    $("#f-activate2").classList.remove("hidden");
    $("#act-pass").value = "";
  } catch (e) {
    toast(e.status === 409 ? "Cet établissement a déjà une clé." : e.status === 422 ? "Mot de passe trop faible ou trop courant." : "Invitation invalide ou expirée.", true);
  } finally { busy(btn, false); }
});

$("#f-activate2").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  const btn = ev.submitter;
  busy(btn, true);
  try {
    const { kp, token, keyPass } = S.pending;
    await raw("/activation/confirm", { method: "POST", auth: false, body: { invitation_token: token, code: $("#act-code").value.trim() } });
    const file = await wrapSecretKey(kp.secretKey, kp.publicKey, keyPass);
    saveFiles([file]);
    downloadRing([file], "cle-referent.json");
    S.pending = null;
    $("#act-code").value = ""; $("#act-token").value = ""; $("#act-key-pass").value = "";
    toast("Compte activé. Une copie chiffrée de la clé a été téléchargée : conservez-la ailleurs.");
    adoptKey(kp.secretKey);
  } catch {
    toast("Code incorrect ou invitation expirée.", true);
  } finally { busy(btn, false); }
});

// ---------- étape 2 : connexion ----------
let mfaToken = null;
function loginError(text) { const e = $("#login-err"); e.textContent = text; e.classList.remove("hidden"); }
$("#f-login").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  const btn = ev.submitter;
  busy(btn, true);
  try {
    const r = await raw("/auth/login", { method: "POST", auth: false, body: { email: $("#login-email").value.trim(), password: $("#login-pass").value } });
    mfaToken = r.mfa_token;
    $("#login-pass").value = "";
    $("#login-err").classList.add("hidden");
    $("#f-login").classList.add("hidden");
    $("#f-mfa").classList.remove("hidden");
    if (S.demo) { try { $("#mfa-code").value = (await (await fetch("/demo/totp")).json()).code; } catch {} }
    $("#mfa-code").focus();
  } catch (e) {
    loginError(e.status === 429 ? "Trop de tentatives : patientez une minute." : "Identifiants incorrects.");
  } finally { busy(btn, false); }
});
$("#f-mfa").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  const btn = ev.submitter;
  busy(btn, true);
  try {
    const t = await raw("/auth/mfa", { method: "POST", auth: false, body: { mfa_token: mfaToken, code: $("#mfa-code").value.trim() } });
    S.access = t.access_token; S.refresh = t.refresh_token;
    S.email = $("#login-email").value.trim();
    $("#mfa-code").value = ""; mfaToken = null;
    if (!S.secret) { enterKeyStep(true); return; }   // connexion d'abord, clé ensuite
    await startWork();
  } catch (e) {
    loginError(e.status === 429 ? "Trop de tentatives : patientez une minute." : "Code incorrect ou déjà utilisé.");
  } finally { busy(btn, false); }
});

// ---------- étape 3 : dossiers ----------
async function startWork() {
  show("v-work");
  await refreshList();
  S.poll = setInterval(() => { if (document.visibilityState === "visible") refreshList().catch(() => {}); }, 5000);
  resetIdle();
}

async function refreshList() {
  const status = $("#filter").value;
  const data = await api("/cases?limit=100");
  const previous = new Map(S.cases.map((c) => [c.case_id, c]));
  S.all = data.items.sort((a, b) => b.created_at.localeCompare(a.created_at));
  S.cases = status ? S.all.filter((c) => c.status === status) : S.all;
  renderCounts();
  renderList();
  const cur = S.current && S.cases.find((c) => c.case_id === S.current);
  const before = previous.get(S.current);
  if (cur && before && (cur.message_count !== before.message_count || cur.status !== before.status) && !document.activeElement?.matches("#reply")) openCase(S.current, true);
}
$("#filter").addEventListener("change", () => refreshList().catch(() => {}));
$("#refresh").addEventListener("click", () => refreshList().catch(() => toast("Actualisation impossible.", true)));
for (const b of document.querySelectorAll(".navbtn[data-filter]")) {
  b.addEventListener("click", () => {
    $("#filter").value = b.dataset.filter;
    for (const x of document.querySelectorAll(".navbtn[data-filter]")) x.classList.toggle("on", x === b);
    refreshList().catch(() => {});
  });
}
function renderCounts() {
  $("#n-all").textContent = String(S.all.length);
  for (const k of Object.keys(STATUS)) $("#n-" + k).textContent = String(S.all.filter((c) => c.status === k).length);
}

function renderList() {
  const box = $("#cases");
  if (!S.cases.length) { box.replaceChildren(el("div", "empty", "Aucun dossier pour le moment.")); return; }
  box.replaceChildren(...S.cases.map((c) => {
    const card = el("div", "card" + (c.case_id === S.current ? " on" : ""));
    card.tabIndex = 0; card.setAttribute("role", "button");
    const top = el("div", "row");
    const name = el("span", "ctitle");
    if (c.status === "new") name.append(el("span", "dot"));
    name.append("Signalement #" + c.case_id.slice(0, 6).toUpperCase());
    top.append(name, el("span", "ctime mono", when(c.created_at)));
    card.append(top, el("div", "prev", `${c.message_count} message${c.message_count > 1 ? "s" : ""} chiffré${c.message_count > 1 ? "s" : ""}`), el("span", "pill " + c.status, STATUS[c.status]));
    const go = () => openCase(c.case_id);
    card.addEventListener("click", go);
    card.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); go(); } });
    return card;
  }));
}

class KeyMissing extends Error {}
// La clé qui protège un dossier est celle de l'époque où il a été créé (rotation des clés).
async function sessionKeysFor(caseId, clientPubB64, referentPubB64) {
  if (!S.keys.has(caseId)) {
    const secret = referentPubB64 ? S.ring.get(referentPubB64) : S.secret;
    if (!secret) throw new KeyMissing();
    S.keys.set(caseId, await C.sessionKeys(secret, b64d(clientPubB64), caseId));
  }
  return S.keys.get(caseId);
}

async function openCase(id, keepScroll = false) {
  S.current = id;
  renderList();
  let detail;
  try { detail = await api("/cases/" + id); } catch { toast("Dossier introuvable.", true); return; }
  let keys;
  try { keys = await sessionKeysFor(id, detail.client_pub, detail.referent_pub); }
  catch (e) {
    if (!(e instanceof KeyMissing)) throw e;
    $("#detail").replaceChildren(el("div", "empty", "La clé de ce dossier n'est plus disponible dans ce navigateur : elle a été détruite, ou le trousseau importé ne la contient pas. Le contenu reste illisible, même pour nous."));
    return;
  }
  const detailBox = $("#detail");
  const oldThread = $("#thread");
  const scroll = oldThread ? oldThread.scrollTop : 0;

  const head = el("div", "head row");
  const title = el("div", "htitle");
  const hid = el("div"); hid.append(el("b", "", "Signalement #" + id.slice(0, 6).toUpperCase()), el("span", "safe", "Clé d'expéditeur jetable · Déchiffré localement"));
  title.append(el("span", "avatar sm", "#"), hid);
  const sel = el("select"); sel.setAttribute("aria-label", "Statut du dossier");
  sel.append(new Option(STATUS[detail.status], detail.status, true, true), ...NEXT[detail.status].map((s) => new Option("→ " + STATUS[s], s)));
  sel.disabled = !NEXT[detail.status].length;
  sel.addEventListener("change", async () => {
    try { await api(`/cases/${id}/status`, { method: "PATCH", body: { status: sel.value } }); toast("Statut mis à jour."); }
    catch { toast("Changement de statut refusé.", true); }
    await refreshList(); openCase(id, true);
  });
  head.append(title, sel);

  const thread = el("div", "thread"); thread.id = "thread";
  let verified = true;
  for (let i = 0; i < detail.envelopes.length; i++) {
    const env = detail.envelopes[i];
    const bubble = el("div", "msg " + env.direction);
    try {
      const p = decodePayload(C.openEnvelope(env.direction === "e2r" ? keys.e2r : keys.r2e, id, env, i));
      await renderPayload(bubble, p, id);
    } catch (e) {
      verified = false;
      bubble.classList.add("bad");
      bubble.textContent = e instanceof VerificationError ? "⚠ Message dont l'authenticité n'a pas pu être vérifiée (non affiché)." : "⚠ Message illisible.";
    }
    bubble.append(el("time", "", (env.direction === "e2r" ? "Élève" : "Référent") + " · " + when(env.created_at)));
    thread.append(bubble);
  }

  const bar = el("form", "bar");
  const ta = el("textarea"); ta.id = "reply"; ta.placeholder = "Répondre de manière chiffrée à #" + id.slice(0, 6).toUpperCase() + "…"; ta.maxLength = 4000; ta.setAttribute("aria-label", "Réponse");
  const send = el("button", "btn pri send", "Envoyer"); send.type = "submit";
  const closed = detail.status === "closed";
  ta.disabled = send.disabled = closed;
  if (closed) ta.placeholder = "Dossier clos";
  bar.append(ta, send);
  bar.addEventListener("submit", async (ev) => {
    ev.preventDefault();
    const text = ta.value.trim();
    if (!text) return;
    send.disabled = true;
    try {
      const body = C.sealEnvelope(keys.r2e, id, "r2e", detail.envelopes.length, enc.encode(JSON.stringify({ v: 1, t: "text", body: text })));
      await api(`/cases/${id}/messages`, { method: "POST", body });
      ta.value = "";
      toast("Réponse envoyée, chiffrée.");
    } catch (e) {
      toast(e.status === 409 ? "Le dossier a changé : relu, réessayez." : e instanceof RangeError ? "Message trop long." : "Envoi impossible.", true);
    }
    await refreshList(); openCase(id);
  });
  ta.addEventListener("keydown", (e) => { if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) bar.requestSubmit(); });

  const children = [head];
  if (!verified) { const w = el("div", "head err", "Au moins un message n'a pas passé la vérification : ne vous y fiez pas et signalez-le."); children.push(w); }
  children.push(thread, bar);
  detailBox.replaceChildren(...children);
  thread.scrollTop = keepScroll ? scroll : thread.scrollHeight;
}

const SAFE_INLINE = new Set(["image", "audio", "video"]);
async function renderPayload(bubble, p, caseId) {
  if (p.t === "text") { bubble.textContent = p.body; return; }
  if (p.t !== "file") throw new VerificationError("type");
  const kind = String(p.mime).split("/")[0];
  const label = p.name ? `${p.name} (${Math.ceil(p.size / 1024)} Kio)` : `${p.mime} (${Math.ceil(p.size / 1024)} Kio)`;
  const load = async () => {
    const blob = await api(`/cases/${caseId}/attachments/${p.blob}`, { blob: true });
    return C.openAttachment(b64d(p.key), caseId, blob);
  };
  const objectUrl = (bytes, mime) => { const u = URL.createObjectURL(new Blob([bytes], { type: mime })); S.urls.push(u); return u; };
  if (SAFE_INLINE.has(kind) && /^[a-z]+\/[a-z0-9.+-]+$/i.test(p.mime)) {
    const bytes = await load();
    const node = el(kind === "image" ? "img" : kind);
    node.src = objectUrl(bytes, p.mime);
    if (kind !== "image") node.controls = true; else node.alt = p.name || "Image reçue";
    bubble.append(node);
    return;
  }
  // Documents : jamais interprétés par le navigateur, seulement proposés au téléchargement (ou lus en texte brut).
  const btn = el("button", "btn", "Déchiffrer « " + label + " »");
  btn.type = "button";
  btn.addEventListener("click", async () => {
    btn.disabled = true;
    try {
      const bytes = await load();
      if (/^text\/(plain|csv|markdown)$/.test(p.mime)) {
        const pre = el("pre"); pre.textContent = new TextDecoder().decode(bytes.slice(0, 20000));
        btn.replaceWith(pre);
      } else {
        const a = el("a", "", "Enregistrer « " + (p.name || "document") + " »");
        a.href = objectUrl(bytes, "application/octet-stream");
        a.download = String(p.name || "document").replace(/[^\p{L}\p{N}._ -]/gu, "_").slice(0, 80);
        btn.replaceWith(a);
      }
    } catch { btn.textContent = "Fichier non vérifiable"; }
  });
  bubble.append(btn);
}

// ---------- clés : rotation et destruction ----------
// Rotation : nouvelle paire créée dans ce navigateur, clé publique enregistrée (code TOTP frais exigé).
// Les nouveaux dossiers utilisent la nouvelle clé ; les anciens gardent la leur. Destruction : la clé secrète d'une
// époque dont tous les dossiers sont terminés est effacée ici ; ces dossiers deviennent illisibles pour tous, sauf l'élève.
const wipeCache = () => { for (const k of S.keys.values()) { C.wipe(k.e2r); C.wipe(k.r2e); } S.keys.clear(); };
async function openKeys() {
  S.current = null;
  renderList();
  for (const x of document.querySelectorAll(".navbtn")) x.classList.toggle("on", x.id === "nav-keys");
  let list;
  try { list = (await api("/keys")).items; } catch { toast("Liste des clés indisponible.", true); return; }
  const wrap = el("div", "keys");
  wrap.append(el("h2", "", "Clés de chiffrement"));
  wrap.append(el("p", "note", "Chaque dossier est protégé par la clé en vigueur le jour de sa création. Une rotation protège les nouveaux dossiers par une nouvelle clé. Détruire une ancienne clé rend ses dossiers illisibles pour quiconque volerait ensuite votre trousseau ou votre phrase secrète."));
  for (const k of list) wrap.append(keyCard(k));
  wrap.append(rotateForm());
  const bk = el("button", "btn", "Télécharger une sauvegarde du trousseau");
  bk.type = "button";
  bk.addEventListener("click", () => downloadRing(savedFiles()));
  wrap.append(bk);
  $("#detail").replaceChildren(wrap);
}
function keyCard(k) {
  const open = (k.cases.new || 0) + (k.cases.in_review || 0) + (k.cases.awaiting_student || 0);
  const done = (k.cases.resolved || 0) + (k.cases.closed || 0);
  const card = el("div", "keycard");
  const head = el("div", "row");
  head.append(el("b", "mono", C.fingerprint(b64d(k.pub))),
    el("span", "pill " + (k.retired_at ? "closed" : k.current ? "resolved" : "in_review"), k.retired_at ? "Détruite" : k.current ? "En vigueur" : "Ancienne"));
  card.append(head, el("div", "dim", `Créée le ${when(k.created_at)} · ${open} dossier${open > 1 ? "s" : ""} ouvert${open > 1 ? "s" : ""} · ${done} terminé${done > 1 ? "s" : ""} · ${S.ring.has(k.pub) ? "présente dans ce navigateur" : "absente de ce navigateur"}`));
  if (!k.current && !k.retired_at && S.ring.has(k.pub)) {
    if (open > 0) { card.append(el("div", "dim", "Elle sert encore : terminez ou fermez ces dossiers avant de la détruire.")); return card; }
    const f = el("form", "inline");
    const code = el("input"); code.type = "text"; code.inputMode = "numeric"; code.maxLength = 6; code.placeholder = "Code à 6 chiffres"; code.autocomplete = "one-time-code"; code.setAttribute("aria-label", "Code d'authentification");
    const go = el("button", "btn danger", "Détruire définitivement"); go.type = "submit";
    f.append(code, go);
    f.addEventListener("submit", async (ev) => {
      ev.preventDefault();
      if (!confirm("Détruire définitivement cette clé ? Ses dossiers ne pourront plus jamais être lus depuis cet espace. Pensez à détruire aussi vos anciennes sauvegardes du trousseau.")) return;
      go.disabled = true;
      try {
        await api(`/keys/${k.id}/retire`, { method: "POST", body: { code: code.value.trim() } });
        const secret = S.ring.get(k.pub);
        if (secret) C.wipe(secret);
        S.ring.delete(k.pub);
        wipeCache();
        saveFiles(savedFiles().filter((x) => b64e(b64d(x.pub)) !== k.pub));
        toast("Clé détruite. Détruisez aussi les anciennes sauvegardes du trousseau.");
        await openKeys();
      } catch (e) {
        toast(e.status === 401 ? "Code incorrect ou déjà utilisé : attendez le prochain." : e.status === 409 ? "Cette clé sert encore." : "Destruction refusée.", true);
        go.disabled = false;
      }
    });
    card.append(f);
  }
  return card;
}
function rotateForm() {
  const f = el("form", "keycard rotate");
  f.append(el("b", "", "Faire une rotation"), el("div", "dim", "Une nouvelle clé est créée dans ce navigateur, protégée par votre phrase secrète. Communiquez ensuite sa nouvelle empreinte dans l'établissement."));
  const pass = el("input"); pass.type = "password"; pass.placeholder = "Votre phrase secrète"; pass.autocomplete = "current-password"; pass.setAttribute("aria-label", "Phrase secrète");
  const code = el("input"); code.type = "text"; code.inputMode = "numeric"; code.maxLength = 6; code.placeholder = "Code à 6 chiffres"; code.autocomplete = "one-time-code"; code.setAttribute("aria-label", "Code d'authentification");
  const go = el("button", "btn pri", "Créer une nouvelle clé"); go.type = "submit";
  const row = el("div", "inline"); row.append(pass, code, go);
  f.append(row);
  f.addEventListener("submit", async (ev) => {
    ev.preventDefault();
    go.disabled = true;
    const before = savedFiles();
    try {
      await unwrapSecretKey(before[before.length - 1], pass.value);        // vérifie la phrase secrète
      const kp = C.generateKeypair();
      const file = await wrapSecretKey(kp.secretKey, kp.publicKey, pass.value);
      saveFiles([...before, file]);                                       // d'abord en local : jamais de clé publiée sans secret
      try { await api("/keys/rotate", { method: "POST", body: { new_pub: b64e(kp.publicKey), code: code.value.trim() } }); }
      catch (e) { saveFiles(before); throw e; }
      S.ring.set(b64e(kp.publicKey), kp.secretKey);
      S.secret = kp.secretKey; S.pub = kp.publicKey; S.fp = C.fingerprint(kp.publicKey);
      $("#fp-badge").textContent = S.fp;
      downloadRing(savedFiles());
      toast("Nouvelle clé en vigueur : " + S.fp + ". Sauvegarde du trousseau téléchargée.");
      await openKeys();
    } catch (e) {
      toast(e instanceof VerificationError ? "Phrase secrète incorrecte." : e.status === 401 ? "Code incorrect ou déjà utilisé : attendez le prochain." : "Rotation refusée.", true);
      go.disabled = false;
    }
  });
  return f;
}
$("#nav-keys").addEventListener("click", () => openKeys());
for (const b of document.querySelectorAll(".navbtn[data-filter]")) b.addEventListener("click", () => $("#nav-keys").classList.remove("on"));

// ---------- démarrage ----------
$("#host").textContent = location.host;
(async () => {
  if (!crypto.subtle) {
    $("#v-key").innerHTML = "";
    $("#v-key").append(el("p", "err", "Ce navigateur n'offre pas le chiffrement natif : ouvrez cette page via https ou http://localhost."));
    show("v-key");
    return;
  }
  try {
    const info = await (await fetch("/demo/info", { cache: "no-store" })).json();
    if (info.demo) {
      S.demo = true;
      $("#est").textContent = info.establishment + " · code d'établissement " + info.join_code;
      $("#demo-box").classList.remove("hidden");
      $("#demo-btn").addEventListener("click", async () => {
        const d = await (await fetch("/demo/credentials", { cache: "no-store" })).json();
        adoptKey(b64d(d.secret_key));
        $("#login-email").value = d.email; $("#login-pass").value = d.password;
        toast("Clé de démonstration chargée en mémoire. Identifiants préremplis.");
      });
    }
  } catch { /* pas en mode démonstration */ }
  if (S.demo) enterKeyStep(); else enterLogin();
})();
$("#to-activate").addEventListener("click", () => enterKeyStep());
$("#back-login").addEventListener("click", () => enterLogin());
