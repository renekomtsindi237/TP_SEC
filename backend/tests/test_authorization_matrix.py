"""Matrice d'autorisation (docs/07 §3) : une ligne = un test. Tout refus = 404 uniforme."""
import pytest

from conftest import open_case, seal, b64


@pytest.fixture
def world(client, ref_a, ref_b, ref_a_headers, ref_b_headers):
    st = open_case(client, ref_a)
    return {"st": st, "A": ref_a_headers, "B": ref_b_headers}


def test_ref_other_establishment_gets_uniform_404(client, world):
    cid = world["st"].case_id
    other = world["B"]
    unknown = "00000000-0000-4000-8000-000000000000"
    real = client.get(f"/v1/referent/cases/{cid}", headers=other)
    fake = client.get(f"/v1/referent/cases/{unknown}", headers=other)
    assert real.status_code == fake.status_code == 404
    assert real.json().keys() == fake.json().keys()
    assert real.json()["title"] == fake.json()["title"]


@pytest.mark.parametrize("method,path,body", [
    ("get", "/v1/referent/cases/{cid}", None),
    ("patch", "/v1/referent/cases/{cid}/status", {"status": "in_review"}),
    ("get", "/v1/referent/cases/{cid}/attachments/00000000-0000-4000-8000-000000000000", None),
])
def test_ref_other_establishment_denied(client, world, method, path, body):
    r = getattr(client, method)(path.format(cid=world["st"].case_id), headers=world["B"],
                                **({"json": body} if body else {}))
    assert r.status_code == 404


def test_ref_other_establishment_cannot_reply(client, world):
    st = world["st"]
    r = client.post(f"/v1/referent/cases/{st.case_id}/messages",
                    json=seal(st.key, st.case_id, "r2e", 1, b"x"), headers=world["B"])
    assert r.status_code == 404


def test_list_is_scoped(client, ref_b, world):
    assert client.get("/v1/referent/cases", headers=world["B"]).json()["items"] == []
    assert len(client.get("/v1/referent/cases", headers=world["A"]).json()["items"]) == 1


def test_student_cannot_reach_other_case(client, ref_a):
    s1, s2 = open_case(client, ref_a), open_case(client, ref_a)
    r = client.get(f"/v1/public/cases/{s2.case_id}/messages", headers=s1.headers)
    assert r.status_code == 404
    # jeton du dossier 1 présenté avec l'identifiant du dossier 2 dans l'en-tête
    forged = {"Authorization": f"Case {s2.case_id}.{b64(s1.token)}"}
    assert client.get(f"/v1/public/cases/{s2.case_id}/messages", headers=forged).status_code == 404
    assert client.get(f"/v1/public/cases/{s2.case_id}/messages", headers=s1.headers).status_code == 404


@pytest.mark.parametrize("header", [None, "", "Case", "Case x", "Case .", "Bearer abc", "Case a.b.c",
                                    "Case 00000000-0000-4000-8000-000000000000.AAAA"])
def test_student_bad_credentials_uniform(client, ref_a, header):
    st = open_case(client, ref_a)
    h = {"Authorization": header} if header is not None else {}
    r = client.get(f"/v1/public/cases/{st.case_id}/messages", headers=h)
    assert r.status_code == 404


def test_admin_cannot_read_any_content(client, admin, world):
    cid = world["st"].case_id
    for path in (f"/v1/admin/cases/{cid}", f"/v1/admin/cases", f"/v1/referent/cases/{cid}",
                 f"/v1/referent/cases", f"/v1/public/cases/{cid}/messages"):
        assert client.get(path, headers=admin).status_code in (401, 404, 405)


def test_referent_token_rejected_on_admin_surface(client, world):
    for path in ("/v1/admin/establishments", "/v1/admin/stats", "/v1/admin/audit"):
        assert client.get(path, headers=world["A"]).status_code == 401
    assert client.post("/v1/admin/establishments", json={"name": "Pirate"}, headers=world["A"]).status_code == 401


def test_admin_token_rejected_on_referent_surface(client, admin, world):
    assert client.get("/v1/referent/cases", headers=admin).status_code == 401


def test_anonymous_rejected_everywhere(client, world):
    cid = world["st"].case_id
    for method, path in [("get", "/v1/referent/cases"), ("get", f"/v1/referent/cases/{cid}"),
                         ("get", "/v1/admin/establishments"), ("get", "/v1/admin/audit"),
                         ("get", "/v1/admin/stats")]:
        assert getattr(client, method)(path).status_code == 401


def test_referent_cannot_create_case_or_use_student_routes(client, world):
    cid = world["st"].case_id
    assert client.get(f"/v1/public/cases/{cid}/messages", headers=world["A"]).status_code == 404
    assert client.delete(f"/v1/public/cases/{cid}", headers=world["A"]).status_code == 404


def test_revoked_referent_loses_access_immediately(client, admin, ref_a, ref_a_headers):
    assert client.get("/v1/referent/cases", headers=ref_a_headers).status_code == 200
    assert client.post(f"/v1/admin/referents/{ref_a.referent_id}:revoke", headers=admin).status_code == 200
    assert client.get("/v1/referent/cases", headers=ref_a_headers).status_code == 401
