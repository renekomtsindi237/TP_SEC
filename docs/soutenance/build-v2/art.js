// Illustrations vectorielles dessinées à la main (SVG -> PNG), aucune image de banque.
const sharp = require("sharp");

const BG = "#0b1326", PANEL = "#131b2e", PANEL2 = "#1a2440", ICE = "#b4c5ff", GREEN = "#4ae176", ORANGE = "#ffb95f", MUTED = "#6f7c9c", LINE = "#2a3760";

const key = (x, y, s = 1, c = GREEN) => `
  <g transform="translate(${x} ${y}) scale(${s})" fill="none" stroke="${c}" stroke-width="7" stroke-linecap="round" stroke-linejoin="round">
    <circle cx="0" cy="0" r="14"/><path d="M14 0H62M48 0v14M60 0v10"/></g>`;

const lock = (x, y, s = 1, c = GREEN) => `
  <g transform="translate(${x} ${y}) scale(${s})">
    <path d="M-9 -4v-7a9 9 0 0 1 18 0v7" fill="none" stroke="${c}" stroke-width="4" stroke-linecap="round"/>
    <rect x="-13" y="-4" width="26" height="20" rx="5" fill="${c}"/><circle cx="0" cy="6" r="3" fill="${BG}"/></g>`;

const envelope = (x, y, s = 1) => `
  <g transform="translate(${x} ${y}) scale(${s})">
    <rect x="-46" y="-30" width="92" height="60" rx="12" fill="${PANEL2}" stroke="${ICE}" stroke-width="3"/>
    <path d="M-44 -26L0 5l44 -31" fill="none" stroke="${ICE}" stroke-width="3" stroke-linejoin="round"/>
    <circle cx="0" cy="13" r="15" fill="${BG}" stroke="${GREEN}" stroke-width="2.5"/>${lock(0, 9, 0.6)}</g>`;

const svgs = {};

// Téléphone « calculatrice » avec la serrure cachée
svgs.hero = `<svg xmlns="http://www.w3.org/2000/svg" width="800" height="1040" viewBox="0 0 400 520">
  <circle cx="200" cy="270" r="190" fill="none" stroke="${LINE}" stroke-width="2" stroke-dasharray="3 9"/>
  <circle cx="200" cy="270" r="150" fill="none" stroke="${LINE}" stroke-width="2"/>
  <rect x="95" y="50" width="210" height="420" rx="34" fill="${PANEL2}" stroke="${ICE}" stroke-width="3"/>
  <rect x="106" y="62" width="188" height="396" rx="26" fill="#0e1730"/>
  <rect x="172" y="70" width="56" height="8" rx="4" fill="${PANEL2}"/>
  <rect x="120" y="96" width="160" height="62" rx="14" fill="${PANEL}"/>
  <text x="268" y="142" text-anchor="end" font-family="Segoe UI, Arial, sans-serif" font-size="40" fill="#e6eaf5">0</text>
  ${[0, 1, 2, 3, 4].map(r => [0, 1, 2, 3].map(c => {
    const x = 120 + c * 41, y = 176 + r * 54;
    const op = c === 3, special = r === 4 && c === 2;
    const fill = special ? GREEN : op ? ORANGE : "#27355f";
    return `<rect x="${x}" y="${y}" width="36" height="46" rx="12" fill="${fill}" ${special ? `filter="url(#glow)"` : ""}/>` +
      (special ? `<circle cx="${x + 18}" cy="${y + 19}" r="5.5" fill="${BG}"/><path d="M${x + 15} ${y + 22}h6l2 11h-10z" fill="${BG}"/>` : "");
  }).join("")).join("")}
  <defs><filter id="glow" x="-80%" y="-80%" width="260%" height="260%"><feGaussianBlur stdDeviation="7" result="b"/><feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge></filter></defs>
  <g transform="translate(318 122)"><circle r="34" fill="${PANEL}" stroke="${GREEN}" stroke-width="3"/>
    <path d="M0 -17l15 6v10c0 10-7 17-15 20-8-3-15-10-15-20v-10z" fill="none" stroke="${GREEN}" stroke-width="3.5" stroke-linejoin="round"/>
    <path d="M-6 0l5 5 9-10" fill="none" stroke="${GREEN}" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round"/></g>
  <g transform="translate(70 400)"><circle r="30" fill="${PANEL}" stroke="${ICE}" stroke-width="3"/>${lock(0, -2, 1.1, ICE)}</g>
</svg>`;

// Architecture : téléphone -> serveur aveugle -> navigateur
svgs.arch = `<svg xmlns="http://www.w3.org/2000/svg" width="1800" height="420" viewBox="0 0 1800 420">
  <defs><marker id="ar" markerWidth="12" markerHeight="12" refX="9" refY="6" orient="auto"><path d="M1 1L10 6 1 11z" fill="${ICE}"/></marker></defs>
  <!-- téléphone -->
  <g transform="translate(270 210)">
    <rect x="-82" y="-160" width="164" height="320" rx="30" fill="${PANEL2}" stroke="${ICE}" stroke-width="4"/>
    <rect x="-70" y="-146" width="140" height="292" rx="22" fill="#0e1730"/>
    <rect x="-52" y="-112" width="104" height="26" rx="13" fill="${PANEL}"/><rect x="-52" y="-72" width="78" height="26" rx="13" fill="${PANEL}"/>
    <rect x="-26" y="-32" width="78" height="26" rx="13" fill="#2f4d8f"/><rect x="-52" y="8" width="64" height="26" rx="13" fill="${PANEL}"/>
    <rect x="-52" y="86" width="104" height="36" rx="18" fill="${PANEL}"/>${lock(0, 99, 0.8)}
    <g transform="translate(78 -118)"><circle r="40" fill="${BG}" stroke="${GREEN}" stroke-width="3"/>${key(-30, 0, 0.8)}</g>
  </g>
  <!-- serveur aveugle -->
  <g transform="translate(900 210)">
    ${[-100, -20, 60].map((y, i) => `
      <rect x="-130" y="${y}" width="260" height="68" rx="16" fill="${PANEL2}" stroke="${ICE}" stroke-width="4"/>
      <circle cx="-100" cy="${y + 34}" r="7" fill="${i === 1 ? ORANGE : GREEN}"/>
      ${[0, 1, 2, 3, 4, 5, 6, 7].map(k => `<rect x="${-70 + k * 24}" y="${y + 20 + ((k * 7 + i * 3) % 3) * 6}" width="14" height="${14 + ((k * 5 + i) % 3) * 6}" rx="3" fill="${MUTED}"/>`).join("")}
    `).join("")}
    <g transform="translate(120 -120)"><circle r="42" fill="${BG}" stroke="${ORANGE}" stroke-width="4"/>
      <path d="M-24 0c10-16 38-16 48 0-10 16-38 16-48 0z" fill="none" stroke="${ORANGE}" stroke-width="4"/>
      <circle r="7" fill="${ORANGE}"/><path d="M-26 22L26 -22" stroke="${ORANGE}" stroke-width="5" stroke-linecap="round"/></g>
  </g>
  <!-- ordinateur du référent -->
  <g transform="translate(1530 210)">
    <rect x="-150" y="-132" width="300" height="196" rx="18" fill="${PANEL2}" stroke="${ICE}" stroke-width="4"/>
    <rect x="-138" y="-120" width="276" height="172" rx="10" fill="#0e1730"/>
    <rect x="-120" y="-100" width="86" height="130" rx="8" fill="${PANEL}"/>
    <rect x="-108" y="-86" width="62" height="10" rx="5" fill="${MUTED}"/><rect x="-108" y="-62" width="50" height="10" rx="5" fill="${MUTED}"/><rect x="-108" y="-38" width="58" height="10" rx="5" fill="${MUTED}"/>
    <rect x="-20" y="-98" width="116" height="34" rx="14" fill="#2f4d8f"/><rect x="-20" y="-52" width="86" height="34" rx="14" fill="${PANEL}"/>
    <rect x="-20" y="-6" width="104" height="34" rx="14" fill="#2f4d8f"/>
    <path d="M-170 80h340l-30 -16h-280z" fill="${PANEL2}" stroke="${ICE}" stroke-width="4" stroke-linejoin="round"/>
    <g transform="translate(130 -118)"><circle r="42" fill="${BG}" stroke="${GREEN}" stroke-width="3"/>${key(-32, 0, 0.85)}</g>
  </g>
  <!-- flux chiffrés -->
  <path d="M370 210H720" stroke="${ICE}" stroke-width="4" stroke-dasharray="3 12" stroke-linecap="round" marker-end="url(#ar)"/>
  <path d="M1080 210H1360" stroke="${ICE}" stroke-width="4" stroke-dasharray="3 12" stroke-linecap="round" marker-end="url(#ar)"/>
  ${envelope(545, 210, 1.1)}${envelope(1220, 210, 1.1)}
</svg>`;

// Bouclier : 28 attaques repoussées
svgs.shield = `<svg xmlns="http://www.w3.org/2000/svg" width="1040" height="440" viewBox="0 0 520 220">
  ${[[40, 40], [30, 110], [48, 178]].map(([x, y]) => `<g><path d="M${x} ${y}H${x + 120}" stroke="${ORANGE}" stroke-width="5" stroke-linecap="round" stroke-dasharray="2 12"/><path d="M${x + 118} ${y - 9}l12 9-12 9" fill="none" stroke="${ORANGE}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/></g>`).join("")}
  <path d="M260 14l78 30v58c0 52-34 86-78 104-44-18-78-52-78-104V44z" fill="${PANEL2}" stroke="${GREEN}" stroke-width="7" stroke-linejoin="round"/>
  <path d="M222 108l28 28 52-58" fill="none" stroke="${GREEN}" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
  ${[[418, 60], [440, 118], [410, 170]].map(([x, y]) => `<g stroke="${MUTED}" stroke-width="5" stroke-linecap="round"><path d="M${x - 14} ${y - 14}l28 28M${x + 14} ${y - 14}l-28 28"/></g>`).join("")}
</svg>`;

// Tests : coches alignées
svgs.tests = `<svg xmlns="http://www.w3.org/2000/svg" width="1040" height="440" viewBox="0 0 520 220">
  ${[0, 1, 2].map(i => `<g transform="translate(0 ${i * 70})">
    <rect x="40" y="10" width="440" height="52" rx="16" fill="${PANEL2}" stroke="${LINE}" stroke-width="2"/>
    <circle cx="82" cy="36" r="17" fill="${GREEN}"/><path d="M73 36l7 7 13-14" fill="none" stroke="${BG}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>
    <rect x="116" y="26" width="${[250, 190, 300][i]}" height="12" rx="6" fill="${MUTED}"/><rect x="${116 + [250, 190, 300][i] + 14}" y="26" width="${[50, 110, 0][i]}" height="12" rx="6" fill="${LINE}"/>
  </g>`).join("")}
</svg>`;

// Photo nettoyée : la position disparaît
svgs.photo = `<svg xmlns="http://www.w3.org/2000/svg" width="1040" height="440" viewBox="0 0 520 220">
  <g transform="translate(20 20)">
    <rect width="190" height="150" rx="16" fill="${PANEL2}" stroke="${ICE}" stroke-width="4"/>
    <circle cx="140" cy="46" r="16" fill="${ORANGE}"/>
    <path d="M10 140l56-70 36 40 28-28 54 58z" fill="#2f4d8f"/>
    <g transform="translate(70 34)"><path d="M0 0c-16 0-24 12-24 24 0 20 24 44 24 44s24-24 24-44C24 12 16 0 0 0z" fill="#ff6b6b"/><circle cx="0" cy="22" r="8" fill="${BG}"/></g>
  </g>
  <g stroke="${ICE}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round" fill="none"><path d="M232 100h54M270 82l18 18-18 18"/></g>
  <g transform="translate(310 20)">
    <rect width="190" height="150" rx="16" fill="${PANEL2}" stroke="${GREEN}" stroke-width="4"/>
    <circle cx="140" cy="46" r="16" fill="${ORANGE}"/>
    <path d="M10 140l56-70 36 40 28-28 54 58z" fill="#2f4d8f"/>
    <g transform="translate(150 118)"><circle r="26" fill="${BG}" stroke="${GREEN}" stroke-width="4"/><path d="M-11 0l8 9 15-17" fill="none" stroke="${GREEN}" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/></g>
  </g>
  <text x="115" y="204" text-anchor="middle" font-family="Segoe UI, Arial, sans-serif" font-size="22" fill="${MUTED}">GPS · modèle · date</text>
  <text x="405" y="204" text-anchor="middle" font-family="Segoe UI, Arial, sans-serif" font-size="22" fill="${GREEN}">aucune trace</text>
</svg>`;

// Chemin de la feuille de route
svgs.road = `<svg xmlns="http://www.w3.org/2000/svg" width="160" height="720" viewBox="0 0 80 360">
  <path d="M40 30V330" stroke="${LINE}" stroke-width="4" stroke-dasharray="2 10" stroke-linecap="round" fill="none"/>
</svg>`;

async function render(name, density) {
  return sharp(Buffer.from(svgs[name]), { density: density || 72 }).png().toBuffer();
}

module.exports = { svgs, render, COLORS: { BG, PANEL, PANEL2, ICE, GREEN, ORANGE, MUTED, LINE } };
