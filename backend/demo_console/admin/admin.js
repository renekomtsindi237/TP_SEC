const $ = (s) => document.querySelector(s);
const el = (t, c, x) => { const e = document.createElement(t); if (c) e.className = c; if (x !== undefined) e.textContent = x; return e; };
const S = { new: "Nouveau", in_review: "En cours", awaiting_student: "Attente élève", resolved: "Résolu", closed: "Clos" };
const when = (i) => new Date(i).toLocaleString("fr-FR", { day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit" });
const j = async (u, body) => {
  const r = await fetch(u, body === undefined ? {} : { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
  if (!r.ok) throw new Error(r.status);
  return r.json();
};
const toast = (t, bad) => { const e = $("#toast"); e.textContent = t; e.className = "toast" + (bad ? " bad" : ""); setTimeout(() => e.classList.add("hidden"), 5000); };
const reveal = (label, value) => { const e = $("#created"); e.classList.remove("hidden"); e.replaceChildren(el("div", "dim small", label), el("div", "", value)); };

async function load() {
  const o = await j("/api/admin/overview");
  const t = el("table"); t.append(...[["Établissement", "Référents", "Statut", "Actions"]].map((r) => { const tr = el("tr"); r.forEach((x) => tr.append(el("th", "", x))); return tr; }));
  for (const e of o.establishments) {
    const tr = el("tr"), name = el("td"), cell = el("div", "cell");
    cell.append(el("span", "avatar", e.name.split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase()), el("span", "", e.name));
    name.append(cell);
    const st = el("td"); st.append(el("span", "pill " + (e.has_referent_key ? "resolved" : "new"), e.has_referent_key ? "Clé active" : "En attente de clé"));
    tr.append(name, el("td", "", String(e.referent_count)), st);
    const td = el("td"), rot = el("button", "btn", "Nouveau code"), inv = el("button", "btn", "Inviter un référent");
    rot.addEventListener("click", async () => { try { reveal("Nouveau code d'établissement (affiché une fois)", (await j(`/api/admin/establishments/${e.id}/rotate`, {})).join_code); } catch { toast("Échec", true); } });
    inv.addEventListener("click", async () => {
      const email = prompt("Adresse e-mail du référent à inviter"); if (!email) return;
      try { const r = await j(`/api/admin/establishments/${e.id}/invite`, { email }); reveal("Jeton d'invitation (affiché une fois, valable 72 h)", r.invitation_token); } catch { toast("Invitation refusée (e-mail déjà utilisé ?)", true); }
    });
    td.append(rot, " ", inv); tr.append(td); t.append(tr);
  }
  $("#s-est").textContent = String(o.establishments.length);
  const al = o.stats.alerts_24h || {};
  const total = Object.values(al).reduce((a, b) => a + b, 0);
  $("#s-alerts").textContent = String(total);
  $("#s-alerts").className = total ? "warnc" : "okc";
  $("#s-alerts-d").textContent = `${al["login.echec"] || 0} échec(s) de connexion · ${al["mfa.echec"] || 0} code(s) faux · ${al["refresh.reutilisation"] || 0} jeton(s) rejoué(s)`;
  $("#s-cases").textContent = String(Object.values(o.stats.cases_by_status).reduce((a, b) => a + b, 0));
  $("#ests").replaceChildren(t);
  const c = o.stats.cases_by_status, max = Math.max(1, ...Object.values(c));
  const bars = el("div", "bars"), labels = el("div", "row dim small");
  for (const k of Object.keys(S)) {
    const b = el("div", "bar-col"); const fill = el("div", "bar-fill"); fill.style.height = ((c[k] || 0) / max) * 100 + "%"; fill.title = `${S[k]} : ${c[k] || 0}`;
    b.append(fill); bars.append(b); labels.append(el("span", "", `${S[k]} ${c[k] || 0}`));
  }
  $("#stats").replaceChildren(bars, labels);
  const ch = $("#chain"); ch.textContent = o.audit.chain_valid ? "chaîne intègre" : "chaîne rompue"; ch.className = "pill " + (o.audit.chain_valid ? "resolved" : "new");
  const a = el("table"); const hr = el("tr"); ["#", "Quand", "Qui", "Action"].forEach((x) => hr.append(el("th", "", x))); a.append(hr);
  for (const i of o.audit.items) { const tr = el("tr"); tr.append(el("td", "", String(i.id)), el("td", "", when(i.at)), el("td", "mono", String(i.actor).slice(0, 8)), el("td", "", i.action)); a.append(tr); }
  $("#audit").replaceWith(Object.assign(a, { id: "audit" }));
}
$("#f-est").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  try { reveal("Code d'établissement (affiché une fois)", (await j("/api/admin/establishments", { name: $("#est-name").value.trim() })).join_code); $("#est-name").value = ""; load(); }
  catch { toast("Création refusée", true); }
});
load().catch(() => toast("Serveur injoignable", true));
setInterval(() => document.visibilityState === "visible" && load().catch(() => {}), 6000);
