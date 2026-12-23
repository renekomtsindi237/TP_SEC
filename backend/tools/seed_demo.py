"""Données de démonstration : établissements, référents et dossiers chiffrés, créés PAR L'API (comme de vrais usages).

    python tools/seed_demo.py --api http://127.0.0.1:9000 --data-dir ./demo-local/data --sheet ./demo-local/fiche-demo.md

Prérequis : un serveur neuf démarré avec `python -m app.bootstrap <data-dir>` (crée l'établissement et le référent de
démonstration, `demo.json`). Le script :
  - ajoute deux établissements (collège, école d'ingénieurs) avec un référent chacun et leurs propres clés ;
  - crée des dossiers fictifs à tous les statuts dans les trois établissements : texte, image, document, réponses ;
  - écrit une fiche (identifiants de démonstration, codes en quatre mots) hors du dépôt.

Tout le contenu est fictif. Les messages sont chiffrés avec les vraies clés : le serveur n'en lit rien.
À n'utiliser que sur un environnement de démonstration."""
from __future__ import annotations

import argparse
import json
import secrets
import struct
import sys
import time
import uuid
import zlib
from pathlib import Path

import httpx
import pyotp

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from demo_console import referent_crypto as rc  # noqa: E402
from tools.attack_suite import b64, b64d, bearer, make_establishment, open_case, totp_login  # noqa: E402

TEXT = lambda s: json.dumps({"v": 1, "t": "text", "body": s}, ensure_ascii=False).encode()  # noqa: E731


def png(width: int = 360, height: int = 220) -> bytes:
    """Petite capture d'écran fictive (aucune donnée réelle) : dégradé et faux bulles de conversation."""
    rows = []
    for y in range(height):
        row = bytearray([0])
        for x in range(width):
            r, g, b = 18 + y // 8, 24 + y // 9, 46 + y // 5
            if 30 < y < 70 and 20 < x < 240:
                r, g, b = 60, 72, 110
            if 90 < y < 130 and 110 < x < 340:
                r, g, b = 110, 140, 230
            if 150 < y < 190 and 20 < x < 280:
                r, g, b = 60, 72, 110
            row += bytes((r, g, b))
        rows.append(bytes(row))
    raw = zlib.compress(b"".join(rows), 9)

    def chunk(t: bytes, d: bytes) -> bytes:
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", raw) + chunk(b"IEND", b"")


class Case:
    def __init__(self, http, ref: dict, ref_h: dict, case: dict, label: str):
        self.http, self.ref, self.ref_h, self.c, self.label = http, ref, ref_h, case, label
        self.k_r2e = rc.session_keys(ref["secret_key"], rc.public_key(case["client_secret"]), case["id"])[1]
        self.seq = case["seq"]

    def student(self, text: str) -> None:
        env = rc.seal_envelope(self.c["key"], self.c["id"], "e2r", self.seq, TEXT(text))
        self.http.post(f"/v1/public/cases/{self.c['id']}/messages", json=env, headers=self.c["h"]).raise_for_status()
        self.seq += 1

    def student_file(self, data: bytes, mime: str, name: str | None) -> None:
        file_key = secrets.token_bytes(32)
        blob = rc.seal_attachment(file_key, self.c["id"], data)
        r = self.http.post(f"/v1/public/cases/{self.c['id']}/attachments", content=blob,
                           headers={**self.c["h"], "content-type": "application/octet-stream"})
        r.raise_for_status()
        payload = {"v": 1, "t": "file", "blob": r.json()["blob_id"], "key": b64(file_key), "mime": mime, "size": len(data)}
        if name:
            payload["name"] = name
        env = rc.seal_envelope(self.c["key"], self.c["id"], "e2r", self.seq, json.dumps(payload).encode())
        self.http.post(f"/v1/public/cases/{self.c['id']}/messages", json=env, headers=self.c["h"]).raise_for_status()
        self.seq += 1

    def referent(self, text: str) -> None:
        env = rc.seal_envelope(self.k_r2e, self.c["id"], "r2e", self.seq, TEXT(text))
        self.http.post(f"/v1/referent/cases/{self.c['id']}/messages", json=env, headers=self.ref_h).raise_for_status()
        self.seq += 1

    def status(self, target: str) -> None:
        self.http.patch(f"/v1/referent/cases/{self.c['id']}/status", json={"status": target}, headers=self.ref_h).raise_for_status()


def referent_session(http, who: dict) -> dict:
    return bearer(totp_login(http, "referent", who["email"], who["password"], who["totp_secret"]))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--api", default="http://127.0.0.1:9000")
    ap.add_argument("--data-dir", required=True)
    ap.add_argument("--sheet", required=True)
    args = ap.parse_args()
    demo = json.load(open(Path(args.data_dir) / "demo.json", encoding="utf-8"))
    http = httpx.Client(base_url=args.api, timeout=30)
    adm = demo["admin"]
    admin_h = bearer(totp_login(http, "admin", adm["email"], adm["password"], adm["totp_secret"]))

    # --- établissements et référents -------------------------------------------------------------------
    PASSWORD = "Essai-attaque-2026!"  # mot de passe défini par tools.attack_suite.make_establishment
    est2 = make_establishment(http, admin_h, "Collège Saint-Exupéry", "referent.college@demo.exemple.org")
    est3 = make_establishment(http, admin_h, "Saint Jean Ingénieur", "referent.sji@demo.exemple.org")
    ref1 = {"join_code": demo["join_code"], "secret_key": b64d(demo["referent"]["secret_key"])}
    ref1_h = referent_session(http, demo["referent"])
    ref2_h = bearer(totp_login(http, "referent", est2["email"], PASSWORD, est2["totp"]))
    ref3_h = bearer(totp_login(http, "referent", est3["email"], PASSWORD, est3["totp"]))
    made: list[Case] = []

    def new_case(ref, ref_h, label, text) -> Case:
        case = Case(http, ref, ref_h, open_case(http, ref, text), label)
        made.append(case)
        return case

    # --- Lycée de démonstration : sept dossiers à tous les statuts -------------------------------------
    A = new_case(ref1, ref1_h, "lycée · nouveau (vestiaires)", "Bonjour, depuis deux semaines un groupe se moque de moi dans les vestiaires et partage des photos modifiées. Je n'ose pas en parler devant les autres.")
    B = new_case(ref1, ref1_h, "lycée · nouveau (témoin)", "Je ne suis pas concerné mais je vois tous les midis un élève de seconde se faire prendre son argent près du gymnase. Il a peur d'en parler. Que puis-je faire ?")
    C = new_case(ref1, ref1_h, "lycée · en cours (groupe de classe)", "Dans le groupe de classe, quelqu'un a créé un faux compte avec mon nom et écrit des choses humiliantes. Tout le monde croit que c'est moi.")
    C.status("in_review")
    C.referent("Merci d'avoir écrit ici, vous n'avez pas à donner votre nom. Pouvez-vous me dire depuis quand ce faux compte existe et si vous savez qui l'a vu ?")
    C.student("Depuis lundi. Il y a au moins vingt personnes dans le groupe. Je pense savoir qui, mais je n'ai pas de preuve.")
    D = new_case(ref1, ref1_h, "lycée · attente de l'élève (capture)", "Je reçois des messages d'insultes tous les soirs. Je joins une capture d'écran.")
    D.student_file(png(), "image/png", None)
    D.status("in_review")
    D.referent("Merci, la capture est bien reçue. Je ne partage rien sans votre accord. Ces messages arrivent-ils toujours sur la même application ?")
    D.status("awaiting_student")
    E = new_case(ref1, ref1_h, "lycée · en cours (document)", "Voici le récit de ce qui s'est passé pendant le voyage scolaire, je l'ai écrit pour ne rien oublier.")
    E.student_file("Récit (fictif)\n- Jour 1 : moqueries dans le car.\n- Jour 2 : mon sac est caché.\n- Jour 3 : on m'exclut du repas.\n".encode(), "text/plain", "recit_voyage.txt")
    E.status("in_review")
    E.referent("Merci pour ce récit précis, il m'aide beaucoup. Je prends rendez-vous avec le professeur principal, sans citer votre nom si vous le souhaitez.")
    E.student("D'accord, merci. Je préfère que mon nom ne soit pas cité pour l'instant.")
    F = new_case(ref1, ref1_h, "lycée · résolu", "Un élève de ma classe me bouscule dans les couloirs depuis la rentrée.")
    F.status("in_review")
    F.referent("Je vous crois et je suis là. Je vais voir avec la vie scolaire comment faire cesser cela sans vous exposer.")
    F.status("awaiting_student")
    F.student("Merci. Depuis que la surveillante est plus présente dans le couloir, ça s'est calmé.")
    F.referent("Très bien. Je reste disponible : n'hésitez pas à réécrire ici si cela recommence.")
    F.status("resolved")
    G = new_case(ref1, ref1_h, "lycée · clos", "Je voulais juste savoir si cette application est sûre avant d'écrire.")
    G.status("in_review")
    G.referent("Oui : vos messages sont chiffrés sur votre téléphone, seul le référent peut les lire. Vous pouvez écrire quand vous le souhaitez.")
    G.status("closed")

    # --- Collège Saint-Exupéry -------------------------------------------------------------------------
    ref2 = {"join_code": est2["join_code"], "secret_key": est2["secret_key"]}
    H = new_case(ref2, ref2_h, "collège · nouveau", "Des élèves de 3e m'appellent par un surnom méchant et se moquent de mon poids. Je mange seul à la cantine.")
    I = new_case(ref2, ref2_h, "collège · en cours", "On m'a pris mon téléphone et on a publié une photo de moi sans mon accord.")
    I.status("in_review")
    I.referent("Merci d'avoir eu le courage d'écrire. Cette publication est interdite et nous pouvons la faire retirer. Savez-vous sur quel réseau elle est ?")

    # --- Saint Jean Ingénieur ---------------------------------------------------------------------------
    ref3 = {"join_code": est3["join_code"], "secret_key": est3["secret_key"]}
    J = new_case(ref3, ref3_h, "école · nouveau", "Pendant les projets de groupe, deux personnes m'excluent systématiquement et se moquent de mon accent.")
    K = new_case(ref3, ref3_h, "école · résolu", "Un étudiant de ma promotion m'envoie des messages insistants la nuit.")
    K.status("in_review")
    K.referent("Merci. Ce comportement n'est pas acceptable. Je transmets à la direction des études, avec votre accord uniquement.")
    K.status("awaiting_student")
    K.student("Vous avez mon accord. Merci de m'avoir écouté.")
    K.referent("C'est fait : un entretien a eu lieu et les messages ont cessé. Je clos après votre confirmation.")
    K.status("resolved")

    # --- fiche pour la démonstration (hors du dépôt) -----------------------------------------------------------
    rows = [("Lycée de démonstration", demo["join_code"], demo["referent"]["email"], demo["referent"]["password"], "voir ci-dessous", demo["referent"]["fingerprint"]),
            ("Collège Saint-Exupéry", est2["join_code"], est2["email"], PASSWORD, est2["totp"], None),
            ("Saint Jean Ingénieur", est3["join_code"], est3["email"], PASSWORD, est3["totp"], None)]
    lines = ["# Fiche de démonstration (confidentielle, hors dépôt)", "",
             "Contenu fictif. Ne pas publier. À supprimer après la finale.", "",
             "| Établissement | Code (4 mots) | Référent | Mot de passe | Secret TOTP |", "|---|---|---|---|---|"]
    for name, code, email, pw, totp, _ in rows:
        lines.append(f"| {name} | `{code}` | {email} | {pw} | `{totp if totp != 'voir ci-dessous' else 'compte de démonstration : bouton dédié'}` |")
    lines += ["", "Clés privées des référents « collège » et « Saint Jean Ingénieur » (à importer dans « Importer ma clé ») :", ""]
    for name, who in (("Collège Saint-Exupéry", est2), ("Saint Jean Ingénieur", est3)):
        lines.append(f"- {name} : `{b64(who['secret_key'])}`")
    lines += ["", f"Compte administrateur : {adm['email']} / {adm['password']} (TOTP `{adm['totp_secret']}`).", "",
              "## Dossiers créés", ""] + [f"- `{c.c['id']}` — {c.label}" for c in made]
    Path(args.sheet).write_text("\n".join(lines) + "\n", encoding="utf-8")
    Path(args.sheet).with_suffix(".json").write_text(json.dumps({c.c["id"]: c.label for c in made}, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"{len(made)} dossiers créés dans 3 établissements. Fiche : {args.sheet}")


if __name__ == "__main__":
    main()
