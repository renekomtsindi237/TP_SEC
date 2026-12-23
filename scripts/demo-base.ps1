<#
Démonstration « la base du serveur ne contient rien de lisible » (minute 1:10 du script).
  .\scripts\demo-base.ps1 -Mot "camarade"
Affiche les derniers messages tels qu'ils sont stockés, puis cherche le mot (en clair, en base64, en hexadécimal)
dans la base et dans tous les fichiers du volume du serveur.
#>
param([string]$Mot = "camarade")
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$root = Split-Path -Parent $PSScriptRoot
$py = @'
import base64, os, sqlite3, sys
word = sys.argv[1].encode()
con = sqlite3.connect("file:/data/sentinelle.db?mode=ro", uri=True)
print("Table envelopes : ce que le serveur stocke pour chaque message\n")
print(f"{'id':>3} {'sens':<4} {'seq':>3}  {'octets':>6}  début du contenu chiffré (hexadécimal)")
for i, d, s, ct in con.execute("select id, direction, seq, ciphertext from envelopes order by id desc limit 4"):
    print(f"{i:>3} {d:<4} {s:>3}  {len(ct):>6}  {ct[:28].hex()}…")
print("\nTable cases : métadonnées seulement")
for row in con.execute("select substr(id,1,8), status, created_at from cases order by created_at desc limit 3"):
    print("  ", row)
forms = {"clair": word, "base64": base64.b64encode(word), "base64url": base64.urlsafe_b64encode(word).rstrip(b"="), "hexadécimal": word.hex().encode()}
hits, scanned = {k: 0 for k in forms}, 0
for dirpath, _, files in os.walk("/data"):
    for f in files:
        if f == "demo.json" or f == "secrets.env":
            continue
        scanned += 1
        data = open(os.path.join(dirpath, f), "rb").read()
        for k, v in forms.items():
            hits[k] += data.count(v)
print(f"\nRecherche de « {sys.argv[1]} » dans {scanned} fichier(s) du volume (base + pièces jointes) :")
for k, v in hits.items():
    print(f"  forme {k:<12} : {v} occurrence(s)")
'@
$py | docker compose -f (Join-Path $root 'docker-compose.yml') exec -T -e PYTHONIOENCODING=utf-8 api python - $Mot
