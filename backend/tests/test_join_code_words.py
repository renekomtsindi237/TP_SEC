"""Code d'établissement en mots : génération, saisie tolérante, compatibilité avec les anciens codes."""
from app.services import WORDS, join_code_hash, new_join_code, normalize_join_code


def test_liste_de_mots_valide():
    assert len(WORDS) == 2048 and len(set(WORDS)) == 2048
    assert all(w.isascii() and w.islower() and w.isalpha() and 5 <= len(w) <= 8 for w in WORDS)
    assert len({w[:4] for w in WORDS}) == 2048  # 4 lettres identifient un mot


def test_aucun_mot_inadapte():
    interdits = {"menacer", "frapper", "cruel", "prison", "danger", "pleurer", "hurler", "bataille", "folie"}
    assert not interdits & set(WORDS)


def test_code_genere_quatre_mots_de_la_liste():
    for _ in range(50):
        parts = new_join_code().split("-")
        assert len(parts) == 4 and all(p in WORDS for p in parts)


def test_saisie_tolerante():
    code = new_join_code()
    a, b, c, d = code.split("-")
    variantes = [code, code.upper(), code.replace("-", " "), f"  {a} {b.upper()}-{c}_{d}  ", f"{a[:4]} {b[:4]} {c[:4]} {d[:4]}"]
    attendu = join_code_hash("secret", code)
    assert all(join_code_hash("secret", v) == attendu for v in variantes)


def test_accents_et_oe_ignores():
    from app.services import fold
    assert fold("Épée Œuvre Garçon") == "epee oeuvre garcon"


def test_mots_differents_codes_differents():
    assert join_code_hash("s", "abri-lune-sable-train") != join_code_hash("s", "abri-lune-sable-trame")
    assert join_code_hash("s", new_join_code()) != join_code_hash("t", "x")


def test_ancien_code_de_10_caracteres_reste_valide():
    assert normalize_join_code("59cd-6x6m-um") == normalize_join_code("59CD6X6MUM") == "59CD6X6MUM"
    assert join_code_hash("s", "59CD6X6MUM") == join_code_hash("s", " 59cd 6x6m um ")


def test_parite_avec_l_application():
    """Mêmes entrées et même forme à 4 lettres que test/core/words_test.dart."""
    attendu = "mais-trai-sabl-pomm"
    for v in ["maison train sabler pommade", "Maison  TRAIN-sable_Pommade", " mais trai sabl pomm ", "MAISON-TRAIN-SABLER-POMMADE"]:
        assert normalize_join_code(v) == attendu, v
