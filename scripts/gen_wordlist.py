"""Génère mobile/lib/core/wordlist_fr.dart à partir de backend/app/wordlist_fr.txt (source unique)."""
from pathlib import Path

root = Path(__file__).resolve().parent.parent
words = (root / "backend/app/wordlist_fr.txt").read_text(encoding="ascii").split()
assert len(words) == 2048 and len({w[:4] for w in words}) == 2048
lines = ["// GÉNÉRÉ par scripts/gen_wordlist.py depuis backend/app/wordlist_fr.txt : ne pas modifier à la main.",
         "// Dérivée de la liste française BIP39 (MIT, Pavol Rusnak) : voir backend/app/wordlist_fr.LICENSE.md.",
         "const List<String> kWords = ["]
for i in range(0, 2048, 8):
    lines.append("  " + " ".join(f"'{w}'," for w in words[i:i + 8]))
lines.append("];")
(root / "mobile/lib/core/wordlist_fr.dart").write_text("\n".join(lines) + "\n", encoding="utf-8")
print("ok", len(words))
