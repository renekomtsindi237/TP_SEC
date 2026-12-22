import os
import uuid

from conftest import b64, open_case, seal


def test_full_conversation(client, ref_a, ref_a_headers):
    st = open_case(client, ref_a)
    # le référent voit le dossier, sans contenu en clair
    r = client.get("/v1/referent/cases", headers=ref_a_headers)
    assert [c["case_id"] for c in r.json()["items"]] == [st.case_id]
    assert r.json()["items"][0]["message_count"] == 1
    detail = client.get(f"/v1/referent/cases/{st.case_id}", headers=ref_a_headers).json()
    assert len(detail["envelopes"]) == 1 and detail["status"] == "new"
    # le référent répond (sens r2e, seq suivante)
    env = seal(st.key, st.case_id, "r2e", 1, b"Nous vous ecoutons")
    assert client.post(f"/v1/referent/cases/{st.case_id}/messages", json=env,
                       headers=ref_a_headers).status_code == 201
    assert client.patch(f"/v1/referent/cases/{st.case_id}/status", json={"status": "in_review"},
                        headers=ref_a_headers).status_code == 200
    assert client.patch(f"/v1/referent/cases/{st.case_id}/status", json={"status": "awaiting_student"},
                        headers=ref_a_headers).status_code == 200
    # l'élève récupère la réponse, puis écrit : le statut repart en instruction
    got = client.get(f"/v1/public/cases/{st.case_id}/messages?after=0", headers=st.headers).json()
    assert [e["seq"] for e in got["envelopes"]] == [1] and got["status"] == "awaiting_student"
    env = seal(st.key, st.case_id, "e2r", 2, b"Merci")
    assert client.post(f"/v1/public/cases/{st.case_id}/messages", json=env, headers=st.headers).status_code == 201
    got = client.get(f"/v1/public/cases/{st.case_id}/messages", headers=st.headers).json()
    assert got["status"] == "in_review" and len(got["envelopes"]) == 3


def test_wrong_direction_and_sequence_rejected(client, ref_a, ref_a_headers):
    st = open_case(client, ref_a)
    url = f"/v1/public/cases/{st.case_id}/messages"
    assert client.post(url, json=seal(st.key, st.case_id, "r2e", 1, b"x"), headers=st.headers).status_code == 422
    assert client.post(url, json=seal(st.key, st.case_id, "e2r", 5, b"x"), headers=st.headers).status_code == 409
    assert client.post(url, json=seal(st.key, st.case_id, "e2r", 0, b"x"), headers=st.headers).status_code == 409
    ref_url = f"/v1/referent/cases/{st.case_id}/messages"
    assert client.post(ref_url, json=seal(st.key, st.case_id, "e2r", 1, b"x"), headers=ref_a_headers).status_code == 422


def test_timestamps_are_rounded_to_the_hour(client, ref_a, ref_a_headers):
    st = open_case(client, ref_a)
    item = client.get("/v1/referent/cases", headers=ref_a_headers).json()["items"][0]
    assert item["created_at"].endswith(":00:00Z") and item["updated_at"].endswith(":00:00Z")
    env = client.get(f"/v1/public/cases/{st.case_id}/messages", headers=st.headers).json()["envelopes"][0]
    assert env["created_at"].endswith(":00:00Z")


def test_closed_case_refuses_messages(client, ref_a, ref_a_headers):
    st = open_case(client, ref_a)
    client.patch(f"/v1/referent/cases/{st.case_id}/status", json={"status": "closed"}, headers=ref_a_headers)
    r = client.post(f"/v1/public/cases/{st.case_id}/messages",
                    json=seal(st.key, st.case_id, "e2r", 1, b"x"), headers=st.headers)
    assert r.status_code == 409


def test_invalid_transition_conflict(client, ref_a, ref_a_headers):
    st = open_case(client, ref_a)
    r = client.patch(f"/v1/referent/cases/{st.case_id}/status", json={"status": "resolved"}, headers=ref_a_headers)
    assert r.status_code == 409


def test_attachment_roundtrip_and_delete(client, ref_a, ref_a_headers, settings):
    st = open_case(client, ref_a)
    data = os.urandom(5000)
    h = {**st.headers, "Content-Type": "application/octet-stream"}
    r = client.post(f"/v1/public/cases/{st.case_id}/attachments", content=data, headers=h)
    assert r.status_code == 201
    blob_id = r.json()["blob_id"]
    assert client.get(f"/v1/public/cases/{st.case_id}/attachments/{blob_id}", headers=st.headers).content == data
    detail = client.get(f"/v1/referent/cases/{st.case_id}", headers=ref_a_headers).json()
    assert detail["blobs"] == [{"blob_id": blob_id, "size": 5000}]
    assert client.get(f"/v1/referent/cases/{st.case_id}/attachments/{blob_id}",
                      headers=ref_a_headers).content == data
    assert os.path.exists(os.path.join(settings.blob_dir, blob_id))
    # retrait du dossier par l'élève : messages, blobs et fichiers disparaissent
    assert client.delete(f"/v1/public/cases/{st.case_id}", headers=st.headers).status_code == 204
    assert not os.path.exists(os.path.join(settings.blob_dir, blob_id))
    assert client.get(f"/v1/public/cases/{st.case_id}/messages", headers=st.headers).status_code == 404
    assert client.get(f"/v1/referent/cases/{st.case_id}", headers=ref_a_headers).status_code == 404


def test_attachment_type_and_empty_body(client, ref_a):
    st = open_case(client, ref_a)
    url = f"/v1/public/cases/{st.case_id}/attachments"
    assert client.post(url, content=b"abc", headers={**st.headers, "Content-Type": "text/html"}).status_code == 415
    assert client.post(url, content=b"", headers={**st.headers,
                                                  "Content-Type": "application/octet-stream"}).status_code == 422


def test_attachment_of_other_case_is_unreachable(client, ref_a):
    s1, s2 = open_case(client, ref_a), open_case(client, ref_a)
    h = {**s1.headers, "Content-Type": "application/octet-stream"}
    blob = client.post(f"/v1/public/cases/{s1.case_id}/attachments", content=b"x" * 10, headers=h).json()["blob_id"]
    assert client.get(f"/v1/public/cases/{s2.case_id}/attachments/{blob}", headers=s2.headers).status_code == 404


def test_pagination_cursor(client, ref_a, ref_a_headers):
    ids = {open_case(client, ref_a).case_id for _ in range(5)}
    seen, cursor = [], None
    while True:
        url = "/v1/referent/cases?limit=2" + (f"&cursor={cursor}" if cursor else "")
        page = client.get(url, headers=ref_a_headers).json()
        seen += [c["case_id"] for c in page["items"]]
        cursor = page["next_cursor"]
        if not cursor:
            break
    assert set(seen) == ids and len(seen) == 5
    assert client.get("/v1/referent/cases?cursor=%%%", headers=ref_a_headers).status_code == 422
    assert client.get("/v1/referent/cases?status=nimporte", headers=ref_a_headers).status_code == 422
