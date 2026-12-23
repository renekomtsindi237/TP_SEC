"""Choix de l'établissement par son nom : recherche tolérante, aucune fuite, accès par identifiant."""
from conftest import make_establishment


def _search(client, q):
    return client.get("/v1/public/establishments/search", params={"q": q})


def test_recherche_sans_accent_ni_majuscule(client, admin, clock_totp):
    ref = make_establishment(client, admin, clock_totp, name="Lycée Général Édouard Branly", email="r1@e.org")
    r = _search(client, "edouard")
    assert r.status_code == 200
    assert [h["name"] for h in r.json()] == ["Lycée Général Édouard Branly"]
    assert set(r.json()[0]) == {"id", "name"}  # ni code, ni clé, ni empreinte
    assert _search(client, "LYCEE gen").json()[0]["id"] == r.json()[0]["id"]
    assert ref is not None


def test_moins_de_trois_lettres_ou_inconnu_ne_renvoie_rien(client, admin, clock_totp):
    make_establishment(client, admin, clock_totp, name="Collège Jean Moulin", email="r2@e.org")
    assert _search(client, "").json() == []
    assert _search(client, "je").json() == []
    assert _search(client, "zzzzz").json() == []
    assert _search(client, "x" * 200).json() == []


def test_au_plus_huit_resultats(client, db):
    import uuid
    from app import clock
    from app.models import Establishment
    for i in range(10):
        db.add(Establishment(id=str(uuid.uuid4()), name=f"Ecole Nord {i}", join_code_hash=f"{i:064d}",
                             referent_pub=b"\x01" * 32, active=True, created_at=clock.now()))
    db.add(Establishment(id=str(uuid.uuid4()), name="Ecole Nord Inactive", join_code_hash="f" * 64,
                         referent_pub=b"\x01" * 32, active=False, created_at=clock.now()))
    db.add(Establishment(id=str(uuid.uuid4()), name="Ecole Nord Sans Referent", join_code_hash="e" * 64,
                         referent_pub=None, active=True, created_at=clock.now()))
    db.commit()
    noms = [h["name"] for h in _search(client, "ecole nord").json()]
    assert len(noms) == 8 and not any("Inactive" in n or "Sans" in n for n in noms)


def test_acces_par_identifiant_donne_la_meme_cle_que_le_code(client, ref_a, admin, clock_totp):
    hit = _search(client, "lycée a").json()[0]
    by_id = client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": f"est:{hit['id']}"})
    by_code = client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": ref_a.join_code})
    assert by_id.status_code == 200 and by_id.json()["referent_pub"] == by_code.json()["referent_pub"]


def test_identifiant_invalide_ou_inconnu_404(client, ref_a):
    for bad in ("est:", "est:abc", "est:00000000-0000-4000-8000-000000000000", "est:' OR 1=1"):
        assert client.get("/v1/public/establishments/bundle", headers={"X-Join-Code": bad}).status_code == 404


def test_recherche_limitee_par_ip(client, ref_a):
    codes = [_search(client, "lycee").status_code for _ in range(45)]
    assert 429 in codes and codes[0] == 200
