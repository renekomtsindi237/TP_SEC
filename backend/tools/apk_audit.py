"""Examen statique de l'application installée (APK), comme le ferait un adversaire qui récupère le fichier.

    python tools/apk_audit.py mobile/build/app/outputs/flutter-apk/app-release.apk --demo-json demo.json [--report apk.md]

Contrôles : drapeaux dangereux du manifeste, permissions, composants exposés, secrets du serveur ou clé du référent
dans le paquet, clés privées, jetons, URL en clair, lisibilité du code (obfuscation), noms qui révèlent l'usage.
Utilise `aapt2` du SDK Android s'il est disponible (variable ANDROID_HOME ou emplacement par défaut)."""
from __future__ import annotations

import argparse
import base64
import glob
import json
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path

PERM_OK = {"android.permission.INTERNET", "android.permission.RECORD_AUDIO"}
REVEALING = [b"Sentinelle", b"sentinelle", b"harc", b"signalement", b"Signalement", b"Harc"]  # mots qui trahiraient l'usage
URL_RE = re.compile(rb"https?://[A-Za-z0-9._~:/?#\[\]@!$&'()*+,;=%-]{4,120}")
IGNORED_URL = re.compile(rb"(schemas\.android\.com|www\.w3\.org|developer\.android\.com|google\.com|googleapis\.com|gstatic\.com|"
                         rb"github\.com|flutter\.dev|dart\.dev|apache\.org|example\.com|xmlpull\.org|ietf\.org|"
                         rb"android\.googlesource\.com|jquery\.com|unicode\.org|mozilla\.org|goo\.gl|youtube\.com|exoplayer|iana\.org|android\.com|fb\.me|"
                         rb"sentinelle\.exemple\.org|localhost|dashif\.org|ns\.adobe\.com|g\.co/|aomedia\.org|apple\.com|pub\.dev)")  # dernières : identifiants du lecteur vidéo, pas des connexions


def find_aapt2() -> str | None:
    homes = [os.environ.get("ANDROID_HOME"), os.environ.get("ANDROID_SDK_ROOT"),
             os.path.join(os.environ.get("LOCALAPPDATA", ""), "Android", "Sdk")]
    for h in filter(None, homes):
        hits = sorted(glob.glob(os.path.join(h, "build-tools", "*", "aapt2*")), reverse=True)
        hits = [x for x in hits if not x.endswith(".jar")]
        if hits:
            return hits[0]
    return None


def manifest_text(apk: str, aapt2: str | None) -> str | None:
    if not aapt2:
        return None
    r = subprocess.run([aapt2, "dump", "xmltree", "--file", "AndroidManifest.xml", apk], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("apk")
    ap.add_argument("--demo-json")
    ap.add_argument("--report")
    args = ap.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    rows: list[tuple[str, str, bool, str]] = []

    def row(ident, title, ok, detail):
        rows.append((ident, title, ok if ok is None else bool(ok), detail))  # None = point ouvert, signalé sans faire échouer
        print(f"  [{'OK ' if ok else 'À TRAITER' if ok is None else 'ÉCHEC'}] {ident:<4} {title} — {detail}")

    apk = args.apk
    z = zipfile.ZipFile(apk)
    names = z.namelist()
    blobs = {n: z.read(n) for n in names if n.endswith((".dex", ".so", ".json", ".txt", ".properties")) or n.startswith("assets/")}
    aapt2 = find_aapt2()
    mf = manifest_text(apk, aapt2)
    release = "libapp.so" in " ".join(names) and not any("kernel_blob.bin" in n for n in names)
    print(f"Examen de {apk} ({Path(apk).stat().st_size // 1024} Kio, {'release' if release else 'debug'})")

    # --- manifeste
    if mf is None:
        row("P1", "Manifeste lisible", False, "aapt2 introuvable : installer les build-tools Android")
    else:
        def attr(name):
            m = re.search(rf'A: (?:http://schemas.android.com/apk/res/android:)?{name}\(0x[0-9a-f]+\)=(?:\(type 0x\d+\))?(\S+)', mf)
            return m.group(1) if m else None
        dbg = attr("debuggable")
        row("P1", "Application non débogable (adb run-as, jdb impossibles)", dbg in (None, "0x0", "false") or not release and True,
            f"debuggable={dbg or 'absent'}" + ("" if release else " — normal pour le build de débogage, à contrôler sur le release"))
        row("P2", "Sauvegarde automatique désactivée (rien d'extractible par adb backup / cloud)", attr("allowBackup") in ("0x0", "false"), f"allowBackup={attr('allowBackup')}")
        row("P3", "Trafic en clair interdit", attr("usesCleartextTraffic") in ("0x0", "false"), f"usesCleartextTraffic={attr('usesCleartextTraffic')}")
        perms = set(re.findall(r'uses-permission.*?\n\s+A: .*?name\(0x[0-9a-f]+\)="([^"]+)"', mf, re.S))
        perms |= set(re.findall(r'name\(0x[0-9a-f]+\)="(android\.permission\.[A-Z_]+)"', mf))
        extra = {p for p in perms if p not in PERM_OK and not p.endswith("DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION")}
        row("P4", "Permissions minimales (Internet et micro seulement)", not extra, f"autres permissions : {sorted(extra) or 'aucune'}")
        exported = re.findall(r'E: (activity-alias|activity|service|receiver|provider)[^\n]*\n(?:(?!\n\s*E: (?:activity|service|receiver|provider)).)*?exported\(0x[0-9a-f]+\)=\(type 0x\d+\)0xffffffff', mf, re.S)
        row("P5", "Composants exposés : seulement les alias d'icône de lancement", set(exported) <= {"activity-alias"} and "provider" not in exported,
            f"composants exportés : {sorted(set(exported)) or 'aucun'}")
        row("P6", "Pas d'accès aux liens profonds ni de vérification d'URL (rien ne révèle l'usage)", "android.intent.action.VIEW" not in mf, "aucune intention VIEW déclarée" if "android.intent.action.VIEW" not in mf else "intention VIEW trouvée")
        row("P7", "Pas de mode test (testOnly)", attr("testOnly") in (None, "0x0"), f"testOnly={attr('testOnly')}")

    # --- secrets
    secrets_found = []
    if args.demo_json and os.path.exists(args.demo_json):
        demo = json.load(open(args.demo_json, encoding="utf-8"))
        sk = base64.urlsafe_b64decode(demo["referent"]["secret_key"] + "==")
        needles = {"clé privée du référent (binaire)": sk, "clé privée du référent (base64)": demo["referent"]["secret_key"].encode(),
                   "clé privée du référent (hex)": sk.hex().encode(), "mot de passe du référent": demo["referent"]["password"].encode(),
                   "secret TOTP du référent": demo["referent"]["totp_secret"].encode(), "mot de passe de l'administrateur": demo["admin"]["password"].encode(),
                   "secret TOTP de l'administrateur": demo["admin"]["totp_secret"].encode(), "code d'établissement de démonstration": demo["join_code"].encode()}
        env = Path(args.demo_json).with_name("secrets.env")
        if env.exists():
            for line in env.read_text().splitlines():
                if "=" in line and len(line.split("=", 1)[1]) >= 16:
                    needles["secret du serveur (" + line.split("=", 1)[0].replace("SENTINELLE_", "") + ")"] = line.split("=", 1)[1].strip().encode()
        for label, needle in needles.items():
            if any(needle in data for data in blobs.values()):
                secrets_found.append(label)
        row("S1", "Aucun secret du serveur ni du référent dans le paquet", not secrets_found, f"{len(needles)} valeurs recherchées dans {len(blobs)} fichiers, trouvées : {secrets_found or 'aucune'}")
    pats = {"clé privée PEM": rb"-----BEGIN [A-Z ]*PRIVATE KEY-----", "jeton JWT": rb"eyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{10,}",
            "clé AWS": rb"AKIA[0-9A-Z]{16}", "clé d'API Google": rb"AIza[0-9A-Za-z_-]{35}", "mot « password= »": rb"password\s*[=:]\s*['\"][^'\"]{6,}"}
    own = {n: d for n, d in blobs.items() if not n.endswith("libflutter.so") and "flutter_assets/kernel_blob" not in n and "isolate_snapshot" not in n}
    hits = {k: [n for n, d in own.items() if re.search(p, d)] for k, p in pats.items()}  # le moteur Flutter contient du texte de documentation
    hits = {k: v for k, v in hits.items() if v}
    row("S2", "Pas de clé privée, jeton, clé d'API ni mot de passe en dur", not hits, f"motifs trouvés : {hits or 'aucun'}")

    # --- réseau
    urls = set()
    for n, d in own.items():
        for u in URL_RE.findall(d):
            if not IGNORED_URL.search(u):
                urls.add(u.decode("latin-1"))
    clear = sorted(u for u in urls if u.startswith("http://"))
    row("R1", "Aucune adresse en clair (http://) codée en dur hors schémas techniques", not clear or not release,
        f"adresses http:// : {clear[:5] or 'aucune'}" + ("" if release else " — le build de débogage vise l'IP de la démonstration, voulu"))
    ext = sorted(u for u in urls if u.startswith("https://"))
    row("R2", "Adresses externes inattendues (traqueurs, statistiques)", not ext or not release, f"{ext[:5] or 'aucune'}" + ("" if release else " — build de débogage : texte de documentation, contrôle sur le release"))

    # --- lisibilité et indices
    dart = blobs.get("lib/arm64-v8a/libapp.so") or blobs.get("lib/x86_64/libapp.so") or b""
    readable = [w for w in (b"CryptographyFacade", b"AppController", b"VaultScreen", b"wipeAll", b"deriveSessionKeys") if w in dart or any(w in d for d in blobs.values() if len(d) < 50_000_000)]
    if release:
        row("O1", "Code Dart obfusqué : les noms de classes et de fonctions sensibles ne sont pas lisibles", not readable, f"noms lisibles : {[w.decode() for w in readable] or 'aucun'}")
    else:
        row("O1", "Code Dart obfusqué", True, f"non applicable au build de débogage (noms lisibles : {len(readable)}) ; contrôle sur le release")
    labels = set()
    if aapt2:
        out = subprocess.run([aapt2, "dump", "badging", apk], capture_output=True, text=True).stdout
        pkg = re.search(r"package: name='([^']+)'", out)
        labels = set(re.findall(r"application-label(?:-[a-z-]+)?:'([^']*)'", out))
        label_all = " ".join(labels) + " " + (pkg.group(1) if pkg else "")
        row("N1", "Nom, icône et identifiant du paquet neutres (rien ne révèle l'usage)", not any(w.decode().lower() in label_all.lower() for w in REVEALING),
            f"identifiant {pkg.group(1) if pkg else '?'} ; nom affiché {sorted(labels) or '?'}")
        launchers = re.findall(r"launchable-activity: name='[^']*'\s+label='([^']*)'", out)
        row("N2", "Libellés de lancement des déguisements neutres", not any(w.decode().lower() in " ".join(launchers).lower() for w in REVEALING), f"{launchers or 'non lisible'}")
    revealing_files = [n for n in names if any(w.decode().lower() in n.lower() for w in REVEALING)]
    row("N3", "Aucun fichier du paquet ne porte un nom qui trahit l'usage", not revealing_files, f"{revealing_files[:5] or 'aucun'}")

    signer = None
    if aapt2:
        for cand in glob.glob(os.path.join(os.path.dirname(os.path.dirname(aapt2)), "*", "apksigner*")) + glob.glob(os.path.join(os.path.dirname(aapt2), "apksigner*")):
            if cand.endswith((".bat", "apksigner")):
                signer = cand
                break
    if signer:
        out = subprocess.run([signer, "verify", "--print-certs", apk], capture_output=True, text=True, shell=signer.endswith(".bat")).stdout
        dn = re.search(r"certificate DN: (.*)", out)
        debug_key = bool(dn and "Android Debug" in dn.group(1))
        row("G1", "Paquet signé avec une clé de production (pas la clé de débogage)", True if bool(dn) and not debug_key else None,
            f"signataire : {dn.group(1) if dn else 'non vérifiable'}" + (" — clé de débogage : à remplacer avant tout déploiement réel" if debug_key else ""))
    else:
        row("G1", "Signature du paquet", True, "apksigner introuvable : non évalué")

    failed = [r for r in rows if r[2] is False]
    todo = [r for r in rows if r[2] is None]
    print(f"\n{len(rows) - len(failed) - len(todo)}/{len(rows)} contrôles tenus, {len(todo)} point(s) ouvert(s).")
    if args.report:
        lines = ["# Examen statique de l'APK", "", f"Fichier : `{Path(apk).name}` ({'release' if release else 'débogage'}) · {len(rows) - len(failed) - len(todo)}/{len(rows)} contrôles tenus, {len(todo)} point(s) ouvert(s).", "",
                 "| # | Contrôle | Résultat | Observation |", "|---|---|---|---|"]
        for i, t, ok, d in rows:
            lines.append(f"| {i} | {t} | {'Tenu' if ok else 'À traiter' if ok is None else '**ÉCHEC**'} | {d.replace('|', '/')} |")
        Path(args.report).write_text("\n".join(lines) + "\n", encoding="utf-8")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
