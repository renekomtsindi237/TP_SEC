const fs = require("fs");
const pptxgen = require("pptxgenjs");
const sharp = require("sharp");
const QRCode = require("qrcode");
const React = require("react");
const RDS = require("react-dom/server");
const fa = require("react-icons/fa");
const { render, COLORS: K } = require("./art");
const { applyTheme } = require("C:/Users/Réné/.claude/plugins/cache/anthropic-agent-skills/document-skills/c82f95bc9d46/skills/pptx/scripts/apply_theme.js");

const LOGO = process.env.LOGO || "e:/sec/referent/img/logo.svg";   // remplacer ce fichier par le vrai logo
const OUT = process.env.OUT || "e:/sec/docs/soutenance/Sentinelle-Soutenance-v2.pptx";
const REPO = "https://github.com/renekomtsindi237/TP_SEC";
const DEMO = "https://sentinelle.rene.it.com";

const hex = (c) => c.replace("#", "");
const BG = hex(K.BG), PANEL = hex(K.PANEL), PANEL2 = hex(K.PANEL2), ICE = hex(K.ICE), GREEN = hex(K.GREEN), ORANGE = hex(K.ORANGE), MUTED = hex(K.MUTED), TEXT = "E6EAF5", SOFT = "A9B4D0";
const HEAD = "Cambria", BODY = "Calibri";

const THEME = {
  name: "Sentinelle C-Cret", headFontFace: HEAD, bodyFontFace: BODY,
  colors: { dk1: BG, lt1: "FFFFFF", dk2: PANEL, lt2: TEXT, accent1: ICE, accent2: GREEN, accent3: ORANGE, accent4: "2F4D8F", accent5: MUTED, accent6: PANEL2, hlink: ICE, folHlink: SOFT },
};

async function icon(Comp, color, px = 256) {
  const svg = RDS.renderToStaticMarkup(React.createElement(Comp, { color: "#" + color, size: px }));
  const buf = await sharp(Buffer.from(svg)).png().toBuffer();
  return "image/png;base64," + buf.toString("base64");
}
const b64 = (buf) => "image/png;base64," + buf.toString("base64");

(async () => {
  const logo = b64(await sharp(fs.readFileSync(LOGO), { density: 600 }).resize(512, 512).png().toBuffer());
  const art = {};
  for (const n of ["hero", "arch", "shield", "tests", "photo"]) art[n] = b64(await render(n, 144));
  const qr = b64(await QRCode.toBuffer(REPO, { margin: 1, width: 700, color: { dark: "#" + BG, light: "#FFFFFF" } }));

  const pres = new pptxgen();
  pres.layout = "LAYOUT_16x9";
  pres.theme = { headFontFace: HEAD, bodyFontFace: BODY };
  pres.title = "Sentinelle · Soutenance Équipe C";
  pres.author = "Équipe C · C-Cret";

  pres.defineSlideMaster({
    title: "HERO", background: { color: BG },
    objects: [], slideNumber: undefined,
  });
  pres.defineSlideMaster({
    title: "CONTENT", background: { color: BG },
    objects: [
      { image: { x: 9.0, y: 0.32, w: 0.46, h: 0.46, data: logo, altText: "Logo C-Cret" } },
      { placeholder: { options: { name: "title", type: "title", x: 0.6, y: 0.3, w: 8.2, h: 0.75, fontFace: HEAD, fontSize: 32, bold: true, color: "FFFFFF", valign: "middle", align: "left", margin: 0 }, text: "" } },
    ],
    slideNumber: { x: 0.6, y: 5.2, w: 0.6, h: 0.25, fontFace: BODY, fontSize: 10, color: MUTED },
  });

  const card = (s, x, y, w, h, name, fill = PANEL) =>
    s.addShape(pres.shapes.ROUNDED_RECTANGLE, { x, y, w, h, rectRadius: 0.16, fill: { color: fill }, line: { color: "22305A", width: 0.75 }, objectName: name });
  const txt = (s, t, o) => s.addText(t, Object.assign({ isTextBox: true, margin: 0, fontFace: BODY, color: TEXT }, o));

  /* ---------- 1. Accroche ---------- */
  {
    const s = pres.addSlide({ masterName: "HERO" });
    s.addImage({ data: logo, x: 0.6, y: 0.5, w: 0.62, h: 0.62, altText: "Logo C-Cret" });
    txt(s, [{ text: "C-Cret", options: { bold: true, color: "FFFFFF", fontSize: 18, breakLine: true } }, { text: "Équipe C", options: { color: SOFT, fontSize: 14 } }], { x: 1.4, y: 0.5, w: 3, h: 0.62, valign: "middle" });
    txt(s, "Sentinelle", { x: 0.6, y: 1.5, w: 5.2, h: 1.0, fontFace: HEAD, fontSize: 62, bold: true, color: "FFFFFF", objectName: "Titre" });
    txt(s, "Signaler un harcèlement sans laisser de trace.", { x: 0.6, y: 2.6, w: 4.9, h: 0.95, fontSize: 24, color: ICE, valign: "top" });
    const chips = [["Chiffré de bout en bout", 0.6, 3.78, 2.35], ["Serveur aveugle", 3.08, 3.78, 1.7], ["Invisible sur le téléphone", 0.6, 4.28, 2.6]];
    chips.forEach(([t, x, y, w]) => {
      s.addShape(pres.shapes.ROUNDED_RECTANGLE, { x, y, w, h: 0.4, rectRadius: 0.2, fill: { color: PANEL2 }, line: { color: "2F4D8F", width: 0.75 } });
      txt(s, t, { x, y, w, h: 0.4, fontSize: 14, align: "center", valign: "middle", color: TEXT });
    });
    txt(s, "Défi 3 · Alerte en sécurité   |   Saint Jean Ingénieur · Privacy et Sécurité", { x: 0.6, y: 5.0, w: 5.2, h: 0.35, fontSize: 11, color: MUTED, valign: "middle" });
    s.addImage({ data: art.hero, x: 5.85, y: 0.55, w: 3.45, h: 4.49, altText: "Téléphone déguisé en calculatrice, avec une touche-serrure" });
    s.addNotes("0:00–0:20. Une victime de harcèlement ne doit laisser aucune trace, et personne, pas même le serveur, ne doit pouvoir lire son signalement. Notre application ressemble à une calculatrice. Voyons comment c'est construit, puis la démo.");
  }

  /* ---------- 2. Architecture ---------- */
  {
    const s = pres.addSlide({ masterName: "CONTENT" });
    s.addText("Un serveur qui ne peut rien lire", { placeholder: "title" });
    s.addImage({ data: art.arch, x: 0.5, y: 1.2, w: 9.0, h: 2.1, altText: "Le téléphone envoie un message chiffré au serveur, qui le transmet au navigateur du référent" });
    const cols = [["Téléphone de l'élève", "Chiffre avant d'envoyer", 1.85], ["Serveur", "Ne voit que des octets illisibles", 5.0], ["Navigateur du référent", "Déchiffre sur place", 8.15]];
    cols.forEach(([h, d, cx]) => {
      txt(s, [{ text: h, options: { bold: true, fontSize: 16, color: "FFFFFF", breakLine: true } }, { text: d, options: { fontSize: 14, color: SOFT } }], { x: cx - 1.4, y: 3.42, w: 2.8, h: 0.75, align: "center", valign: "top" });
    });
    card(s, 0.6, 4.3, 3.7, 0.78, "Carte reçu");
    txt(s, [{ text: "Reçu de 12 mots", options: { bold: true, color: GREEN } }, { text: " : retrouver son dossier sans compte.", options: {} }], { x: 0.8, y: 4.3, w: 3.35, h: 0.78, fontSize: 14, valign: "middle" });
    card(s, 4.45, 4.3, 3.6, 0.78, "Carte rotation");
    txt(s, [{ text: "Clés par époque", options: { bold: true, color: ICE } }, { text: " : une fuite n'ouvre qu'une époque.", options: {} }], { x: 4.65, y: 4.3, w: 3.25, h: 0.78, fontSize: 14, valign: "middle" });
    s.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: 8.2, y: 4.3, w: 1.2, h: 0.78, rectRadius: 0.39, fill: { color: GREEN }, line: { color: GREEN, width: 0.5 } });
    txt(s, "Démo", { x: 8.2, y: 4.3, w: 1.2, h: 0.78, fontSize: 17, bold: true, color: BG, align: "center", valign: "middle" });
    s.addNotes("0:20–0:50 puis DÉMO (4 min 30). Le téléphone chiffre (X25519, HKDF, XChaCha20-Poly1305). Le serveur ne stocke que des octets illisibles et des dates arrondies à l'heure. Le référent déchiffre dans son navigateur : sa clé privée ne quitte jamais son poste. Reçu de 12 mots pour retrouver son dossier. Rotation : chaque dossier est lié à la clé du référent en vigueur le jour de sa création ; le référent change de clé quand il veut (code TOTP frais), puis détruit les anciennes quand leurs dossiers sont terminés : une clé volée n'ouvre qu'une époque, et plus rien après destruction. → Lancer la démo : choisir l'établissement par son nom, signaler avec une photo, montrer le reçu, côté référent déchiffrer et répondre, retour côté élève, console admin sans contenu, sortie rapide.");
  }

  /* ---------- 3. Preuves ---------- */
  {
    const s = pres.addSlide({ masterName: "CONTENT" });
    s.addText("Prouvé, pas seulement promis", { placeholder: "title" });
    const cards = [
      ["shield", "28 / 28", "attaques repoussées", "Accès croisés, force brute, jetons forgés, injections."],
      ["tests", "299", "tests automatisés", "156 serveur, 136 mobile, 7 navigateur."],
      ["audit", "0", "faille connue", "Starlette corrigée (14 avis), dépendances épinglées."],
    ];
    const audit = await icon(fa.FaSearch, BG);
    cards.forEach(([img, big, label, desc], i) => {
      const x = 0.6 + i * 3.0;
      card(s, x, 1.2, 2.8, 2.65, "Carte " + label);
      if (i < 2) s.addImage({ data: art[img], x: x + 0.2, y: 1.3, w: 1.65, h: 0.7, altText: label });
      else {
        s.addShape(pres.shapes.OVAL, { x: x + 0.2, y: 1.32, w: 0.66, h: 0.66, fill: { color: ICE }, line: { color: ICE, width: 0.5 } });
        s.addImage({ data: audit, x: x + 0.38, y: 1.5, w: 0.3, h: 0.3, altText: "Audit des dépendances" });
      }
      txt(s, big, { x: x + 0.2, y: 2.05, w: 2.4, h: 0.6, fontFace: HEAD, fontSize: 36, bold: true, color: GREEN, valign: "middle" });
      txt(s, label, { x: x + 0.2, y: 2.65, w: 2.4, h: 0.3, fontSize: 16, bold: true, color: "FFFFFF", valign: "middle" });
      txt(s, desc, { x: x + 0.2, y: 3.0, w: 2.4, h: 0.8, fontSize: 14, color: SOFT, valign: "top" });
    });
    card(s, 0.6, 4.0, 8.8, 1.1, "Bandeau OWASP");
    txt(s, "OWASP Top 10", { x: 0.85, y: 4.08, w: 2.2, h: 0.4, fontSize: 16, bold: true, color: "FFFFFF", valign: "middle", fontFace: HEAD });
    [["2017", 0.85], ["2021", 1.75], ["2025", 2.65], ["API 2023", 3.55], ["Mobile 2024", 4.75]].forEach(([l, x]) => {
      const w = l.length > 5 ? 1.1 : 0.8;
      s.addShape(pres.shapes.ROUNDED_RECTANGLE, { x, y: 4.55, w, h: 0.38, rectRadius: 0.19, fill: { color: GREEN }, line: { color: GREEN, width: 0.5 } });
      txt(s, l, { x, y: 4.55, w, h: 0.38, fontSize: 13, bold: true, color: BG, align: "center", valign: "middle" });
    });
    txt(s, "Chaque catégorie examinée, avec preuves et limites. Pas d'édition 2026 publiée : 2025 est la plus récente.", { x: 6.1, y: 4.1, w: 3.15, h: 0.9, fontSize: 13, color: SOFT, valign: "middle" });
    s.addNotes("5:20–5:40. Nous avons attaqué notre propre solution : 28 attaques sur 28 repoussées, rejouables. 299 tests automatisés. Un audit de dépendances a trouvé 14 avis de sécurité dans Starlette : mis à jour, versions épinglées, plus aucune faille connue. Nous avons passé en revue chaque catégorie du Top 10 OWASP des éditions 2017, 2021 et 2025, plus l'API 2023 et le Mobile 2024 : la matrice avec preuves est dans docs/21. À notre connaissance il n'existe pas d'édition 2026. Un vrai test sur téléphone avait aussi révélé que les photos gardaient leur position : corrigé.");
  }

  /* ---------- 4. Limites et suite ---------- */
  {
    const s = pres.addSlide({ masterName: "CONTENT" });
    s.addText("Nos limites, dites franchement", { placeholder: "title" });
    const ic = {
      key: await icon(fa.FaKey, BG), globe: await icon(fa.FaGlobe, BG), file: await icon(fa.FaFileAlt, BG),
      phone: await icon(fa.FaPhoneAlt, BG), sync: await icon(fa.FaSyncAlt, BG), shield: await icon(fa.FaShieldAlt, BG),
    };
    txt(s, "Ce que nous n'avons pas résolu", { x: 0.6, y: 1.3, w: 4.4, h: 0.35, fontSize: 14, bold: true, color: ORANGE, charSpacing: 1 });
    const lim = [
      ["key", "Pas de secret par message", "La rotation limite la portée, sans l'annuler."],
      ["globe", "Page référent servie par l'opérateur", "Une application signée la remplacerait."],
      ["file", "Documents Word ou PDF", "Ils gardent leurs propriétés : à vérifier."],
    ];
    lim.forEach(([ik, h, d], i) => {
      const y = 1.8 + i * 1.08;
      s.addShape(pres.shapes.OVAL, { x: 0.6, y, w: 0.62, h: 0.62, fill: { color: ORANGE }, line: { color: ORANGE, width: 0.5 } });
      s.addImage({ data: ic[ik], x: 0.78, y: y + 0.18, w: 0.26, h: 0.26, altText: h });
      txt(s, [{ text: h, options: { bold: true, fontSize: 16, color: "FFFFFF", breakLine: true } }, { text: d, options: { fontSize: 14, color: SOFT } }], { x: 1.42, y: y - 0.04, w: 3.5, h: 0.75, valign: "middle" });
    });
    card(s, 5.3, 1.3, 4.1, 3.2, "Carte feuille de route");
    txt(s, "Prochaines étapes", { x: 5.55, y: 1.45, w: 3.6, h: 0.4, fontSize: 18, bold: true, color: GREEN, fontFace: HEAD });
    const road = [
      ["phone", [{ text: "Écran d'urgence discret", options: { breakLine: true } }, { text: "3020 · 3018 · 112", options: { color: SOFT } }]],
      ["sync", "Cliquet par message (Double Ratchet)"],
      ["shield", "Application référent signée"],
    ];
    road.forEach(([ik, t], i) => {
      const y = 2.05 + i * 0.8;
      s.addShape(pres.shapes.OVAL, { x: 5.55, y, w: 0.55, h: 0.55, fill: { color: GREEN }, line: { color: GREEN, width: 0.5 } });
      s.addImage({ data: ic[ik], x: 5.7, y: y + 0.15, w: 0.25, h: 0.25, altText: "icône" });
      txt(s, t, { x: 6.3, y: y - 0.05, w: 2.95, h: 0.65, fontSize: 14, valign: "middle", color: TEXT });
    });
    txt(s, "Un outil honnête vaut mieux qu'une promesse impossible.", { x: 0.6, y: 4.75, w: 8.8, h: 0.4, fontSize: 16, italic: true, color: ICE, valign: "middle" });
    s.addNotes("5:40–5:50. Nous préférons dire nos limites : pas de secret de transmission parfait par message (la rotation par époque limite la portée d'une clé volée), la page du référent est servie par l'opérateur, et les documents Word ou PDF gardent leurs propriétés. La suite : un écran d'urgence discret, un cliquet par message, une application référent signée.");
  }

  /* ---------- 5. Équipe et liens ---------- */
  {
    const s = pres.addSlide({ masterName: "CONTENT" });
    s.addText("Merci, place à vos questions", { placeholder: "title" });
    card(s, 0.6, 1.3, 3.2, 3.75, "Carte code");
    s.addShape(pres.shapes.ROUNDED_RECTANGLE, { x: 0.95, y: 1.55, w: 2.5, h: 2.5, rectRadius: 0.12, fill: { color: "FFFFFF" }, line: { color: "FFFFFF", width: 0.5 } });
    s.addImage({ data: qr, x: 1.05, y: 1.65, w: 2.3, h: 2.3, altText: "QR code vers le dépôt GitHub" });
    txt(s, [{ text: "Code source", options: { bold: true, fontSize: 16, color: "FFFFFF", breakLine: true } }, { text: "github.com/renekomtsindi237/TP_SEC", options: { fontSize: 11, color: SOFT } }], { x: 0.8, y: 4.2, w: 2.8, h: 0.7, align: "center", valign: "top" });
    const team = [["RK", "René Alban Komtsindi"], ["LD", "Loïc Dongmo Tsabou"], ["DK", "Deve Keloko Nanfack"], ["AM", "Alain Mengue Nga Mbida"]];
    team.forEach(([ini, name], i) => {
      const x = 4.1 + (i % 2) * 2.75, y = 1.3 + Math.floor(i / 2) * 0.95;
      s.addShape(pres.shapes.OVAL, { x, y, w: 0.68, h: 0.68, fill: { color: i % 2 ? GREEN : ICE }, line: { color: BG, width: 0.5 } });
      txt(s, ini, { x, y, w: 0.68, h: 0.68, fontSize: 16, bold: true, color: BG, align: "center", valign: "middle" });
      txt(s, name, { x: x + 0.8, y, w: 1.85, h: 0.68, fontSize: 14, color: TEXT, valign: "middle" });
    });
    card(s, 4.1, 3.4, 5.3, 1.65, "Carte démo");
    s.addImage({ data: logo, x: 4.35, y: 3.65, w: 0.55, h: 0.55, altText: "Logo C-Cret" });
    txt(s, [{ text: "Démo en ligne", options: { bold: true, fontSize: 16, color: "FFFFFF", breakLine: true } }, { text: "sentinelle.rene.it.com", options: { fontSize: 18, color: GREEN, bold: true } }], { x: 5.1, y: 3.6, w: 4.1, h: 0.7, valign: "middle" });
    txt(s, "Équipe C · C-Cret · Défi 3, Alerte en sécurité", { x: 4.35, y: 4.45, w: 4.9, h: 0.4, fontSize: 14, color: SOFT, valign: "middle" });
    s.addNotes("5:50–6:00 puis questions (4 min). Laisser cette slide affichée. Préparer : confiance dans le serveur et dans la page référent, confidentialité persistante, perte du reçu, code de contrainte, effacement après 10 codes faux.");
  }

  await pres.writeFile({ fileName: OUT });
  await applyTheme(OUT, THEME);
  console.log("ecrit", OUT);
})().catch((e) => { console.error(e); process.exit(1); });
