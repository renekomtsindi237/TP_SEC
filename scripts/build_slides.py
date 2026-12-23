"""Assemble les diapositives de la soutenance à partir des images produites depuis docs/soutenance/diapositives.html.

    python scripts/build_slides.py        ->  docs/soutenance/Sentinelle-Soutenance.pptx et .pdf

Les images (docs/soutenance/png/diapo-N.png, 1280x720) sont des captures de la page HTML ; le fichier PowerPoint
contient une image par diapositive et le texte à dire en notes du présentateur."""
from pathlib import Path

from PIL import Image
from pptx import Presentation
from pptx.util import Emu

ROOT = Path(__file__).resolve().parent.parent / "docs" / "soutenance"
NOTES = [
    "40 s. Phrase d'accroche : un élève ose parler s'il sait que personne ne peut le lire ni prouver qu'il a parlé. "
    "Trois adversaires : le harceleur qui tient le téléphone, quelqu'un sur le Wi-Fi, un serveur curieux ou piraté. "
    "Nos garanties : le serveur ne stocke que du chiffré, aucun compte côté élève, une application qui ressemble à une calculatrice.",
    "40 s. De gauche à droite : l'élève chiffre sur son téléphone, le serveur stocke des octets illisibles, le référent déchiffre dans son navigateur. "
    "La clé n'existe que sur ces deux appareils. L'administrateur ne voit que des métadonnées. Pas de compte : un reçu de 26 caractères.",
    "50 s. Nous n'inventons rien : libsodium, X25519, HKDF, XChaCha20-Poly1305. Le contexte (dossier, sens, numéro) est lié à chaque message. "
    "Cinq couches de furtivité, dont le code de contrainte et l'effacement par destruction de la clé. "
    "Preuve d'interopérabilité : trois langages lisent les mêmes octets.",
    "40 s. Nous avons attaqué notre propre solution : 28 attaques automatisées contre le serveur en marche, 28 tenues. "
    "Aucun clair dans la base. L'examen de l'APK a conduit à retirer deux permissions inutiles ; reste ouvert : la signature de production. "
    "Dire honnêtement : l'accès au dossier d'un autre établissement répond comme un dossier inexistant.",
    "30 s. Ce que nous ne protégeons pas : un téléphone déjà espionné, la présence de l'application. "
    "Le serveur qui donnerait une fausse clé au référent : atténué par l'empreinte vérifiée hors bande. "
    "Suite : Double Ratchet, TLS et épinglage, envoi de fichiers côté référent, audit externe. Lien du code.",
]

images = [ROOT / "png" / f"diapo-{i}.png" for i in range(1, 6)]
prs = Presentation()
prs.slide_width, prs.slide_height = Emu(12192000), Emu(6858000)  # 16:9
for img, note in zip(images, NOTES):
    slide = prs.slides.add_slide(prs.slide_layouts[6])
    slide.shapes.add_picture(str(img), 0, 0, width=prs.slide_width, height=prs.slide_height)
    slide.notes_slide.notes_text_frame.text = note
prs.save(ROOT / "Sentinelle-Soutenance.pptx")

pages = [Image.open(i).convert("RGB") for i in images]
pages[0].save(ROOT / "Sentinelle-Soutenance.pdf", save_all=True, append_images=pages[1:], resolution=96)
print("ok :", *(p.name for p in sorted(ROOT.glob("Sentinelle-Soutenance.*"))))
