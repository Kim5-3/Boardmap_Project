"""End-to-end API scenarios for listings, moderation, Smart Search, and inquiries."""

from tests.test_api import create_test_admin, register

PNG = ("house.png", b"\x89PNG\r\n\x1a\n" + b"test-image-data", "application/octet-stream")


def auth(response):
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


def login_headers(client, identifier, password):
    response = client.post("/api/v1/auth/login", json={"identifier": identifier, "password": password})
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


def structured_listing(**overrides):
    payload = {
        "name": "Riverside Dormitory",
        "location": "Purok 3, Poblacion 2, Cabadbaran City",
        "barangay": "Poblacion 2",
        "property_type": "Dormitory",
        "description": "Quiet place near the market.",
        "latitude": 9.12301, "longitude": 125.53412,
        "contact_number": "0917 123 4567",
        "security_deposit": 1500, "advance_payment": 1500,
        "gender_policy": "Female Only",
        "rooms": [
            {"room_type": "Dormitory Bed", "total_units": 12, "available_units": 4, "max_occupants": 1,
             "monthly_price": 1200, "bed_arrangement": "Double-deck beds", "bathroom_arrangement": "Shared Bathroom"},
            {"room_type": "Private Room", "total_units": 3, "available_units": 1, "max_occupants": 1,
             "monthly_price": 3500},
        ],
        "features": {
            "amenity": [{"value": "Wi-Fi"}, {"value": "Study Table"}, {"value": "Rooftop garden"}],
            "utility": [{"value": "Electricity Separately Metered", "details": "Submeter, PHP 15/kWh", "amount": 15}],
            "rule": [{"value": "Curfew", "details": "10 PM"}, {"value": "No Smoking"}],
            "safety": [{"value": "CCTV"}],
        },
        "status": "Pending",
    }
    payload.update(overrides)
    return payload


def setup_owner_listing(client, **overrides):
    owner = register(client, role="owner", username="wf_owner", email="wf-owner@example.com")
    owner_headers = auth(owner)
    created = client.post("/api/v1/boarding-houses", headers=owner_headers, json=structured_listing(**overrides))
    assert created.status_code == 201, created.text
    return owner_headers, created.json()


def test_structured_listing_is_stored_and_approval_status_is_authoritative(client):
    owner_headers, listing = setup_owner_listing(client)
    assert listing["status"] == "Pending"
    assert [room["room_type"] for room in listing["rooms"]] == ["Dormitory Bed", "Private Room"]
    assert listing["rooms"][0]["unit"] == "bed"
    assert listing["price"] == "1200.00"  # lowest room price
    assert listing["available_rooms"] == 5
    assert {f["value"] for f in listing["features"]["amenity"]} == {"Wi-Fi", "Study Table", "Rooftop garden"}
    custom = next(f for f in listing["features"]["amenity"] if f["value"] == "Rooftop garden")
    assert custom["is_custom"] is True
    assert listing["features"]["utility"][0]["details"] == "Submeter, PHP 15/kWh"
    assert "dormitory" in listing["type_keys"] and "female" in listing["type_keys"]

    admin = create_test_admin(client)
    approved = client.patch(f"/api/v1/admin/listings/{listing['id']}/status", headers=admin, json={"status": "Approved"})
    assert approved.status_code == 200
    # Test 3: the owner dashboard reads the administrator's decision, not a cached value.
    mine = client.get("/api/v1/owners/me/boarding-houses", headers=owner_headers).json()
    assert mine[0]["status"] == "Approved"
    assert mine[0]["approved_at"] is not None
    notes = client.get("/api/v1/notifications/my", headers=owner_headers).json()
    assert notes[0]["category"] == "listing_status" and notes[0]["boarding_house_id"] == listing["id"]
    # Test 13: a new session still sees the persisted status.
    login = client.post("/api/v1/auth/login", json={"identifier": "wf_owner", "password": "correct-horse-battery"})
    relogged = {"Authorization": f"Bearer {login.json()['access_token']}"}
    assert client.get("/api/v1/owners/me/boarding-houses", headers=relogged).json()[0]["status"] == "Approved"


def test_submission_requires_location_but_drafts_do_not(client):
    owner = register(client, role="owner", username="draft_owner", email="draft-owner@example.com")
    headers = auth(owner)
    payload = structured_listing()
    payload.pop("latitude"); payload.pop("longitude")
    rejected = client.post("/api/v1/boarding-houses", headers=headers, json=payload)
    assert rejected.status_code == 422
    assert "Pin the exact location" in rejected.json()["detail"]
    draft = client.post("/api/v1/boarding-houses", headers=headers, json={**payload, "status": "Draft"})
    assert draft.status_code == 201 and draft.json()["status"] == "Draft"
    assert client.patch(f"/api/v1/boarding-houses/{draft.json()['id']}", headers=headers,
                        json={"status": "Pending"}).status_code == 422
    submitted = client.patch(f"/api/v1/boarding-houses/{draft.json()['id']}", headers=headers,
                             json={"latitude": 9.1, "longitude": 125.5, "status": "Pending"})
    assert submitted.status_code == 200 and submitted.json()["status"] == "Pending"


def test_validation_rejects_bad_rooms_rules_and_coordinates(client):
    owner = register(client, role="owner", username="bad_owner", email="bad-owner@example.com")
    headers = auth(owner)
    over = structured_listing(rooms=[{"room_type": "Single Room", "total_units": 2, "available_units": 3, "monthly_price": 2000}])
    assert client.post("/api/v1/boarding-houses", headers=headers, json=over).status_code == 422
    dupe = structured_listing(rooms=[{"room_type": "Single Room", "monthly_price": 2000}, {"room_type": "single room", "monthly_price": 2100}])
    assert client.post("/api/v1/boarding-houses", headers=headers, json=dupe).status_code == 422
    conflict = structured_listing(features={"rule": [{"value": "Curfew"}, {"value": "No Curfew"}]})
    assert client.post("/api/v1/boarding-houses", headers=headers, json=conflict).status_code == 422
    assert client.post("/api/v1/boarding-houses", headers=headers, json=structured_listing(latitude=95)).status_code == 422
    assert client.post("/api/v1/boarding-houses", headers=headers, json=structured_listing(longitude=None)).status_code == 422


def test_editing_approved_listing_stages_changes_until_admin_review(client, monkeypatch, tmp_path):
    from app.config import settings
    monkeypatch.setattr(settings, "upload_dir", tmp_path)
    owner_headers, listing = setup_owner_listing(client)
    house_id = listing["id"]
    admin = create_test_admin(client)
    client.patch(f"/api/v1/admin/listings/{house_id}/status", headers=admin, json={"status": "Approved"})
    rooms = listing["rooms"]

    # Test 4/5: price and availability apply immediately; name and amenities wait for review.
    edited_rooms = [{**rooms[0], "available_units": 2, "monthly_price": "1300.00"}, rooms[1]]
    response = client.patch(f"/api/v1/boarding-houses/{house_id}", headers=owner_headers, json={
        "rooms": edited_rooms,
        "name": "Riverside Ladies Dormitory",
        "features": {**{k: v for k, v in listing["features"].items()}, "amenity": [{"value": "Wi-Fi"}, {"value": "Refrigerator"}]},
    })
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["save_result"] == "changes_pending_review"
    assert body["status"] == "Approved" and body["has_pending_changes"] is True
    assert set(body["pending_changes"]) == {"name", "features"}
    public = client.get(f"/api/v1/boarding-houses/{house_id}").json()
    assert public["name"] == "Riverside Dormitory"  # approved version stays visible
    assert public["rooms"][0]["available_units"] == 2 and public["rooms"][0]["monthly_price"] == "1300.00"
    assert "pending_changes" not in public or public["pending_changes"] is None

    # A new photo on a live listing is hidden from renters until reviewed.
    uploaded = client.post(f"/api/v1/boarding-houses/{house_id}/images", headers=owner_headers, files={"file": PNG})
    assert uploaded.status_code == 201
    assert uploaded.json()["images"][0]["approved"] is False
    assert client.get(f"/api/v1/boarding-houses/{house_id}").json()["image_urls"] == []

    summary = client.get("/api/v1/admin/summary", headers=admin).json()
    assert summary["listings_with_pending_changes"] == 1
    approved = client.post(f"/api/v1/admin/listings/{house_id}/changes/approve", headers=admin)
    assert approved.status_code == 200
    public = client.get(f"/api/v1/boarding-houses/{house_id}").json()
    assert public["name"] == "Riverside Ladies Dormitory"
    assert {f["value"] for f in public["features"]["amenity"]} == {"Wi-Fi", "Refrigerator"}
    assert len(public["image_urls"]) == 1
    assert client.get("/api/v1/owners/me/boarding-houses", headers=owner_headers).json()[0]["has_pending_changes"] is False
    # Cleared changes are stored as SQL NULL, so the admin badge drops back to 0.
    assert client.get("/api/v1/admin/summary", headers=admin).json()["listings_with_pending_changes"] == 0


def test_photo_only_changes_count_in_admin_badge_and_decision_clears_admin_notification(client, monkeypatch, tmp_path):
    from app.config import settings
    monkeypatch.setattr(settings, "upload_dir", tmp_path)
    owner_headers, listing = setup_owner_listing(client)
    house_id = listing["id"]
    admin = create_test_admin(client)
    client.patch(f"/api/v1/admin/listings/{house_id}/status", headers=admin, json={"status": "Approved"})
    assert client.post(f"/api/v1/boarding-houses/{house_id}/images", headers=owner_headers, files={"file": PNG}).status_code == 201

    # The badge matches the admin's "Changes pending" filter, which includes photo-only changes.
    assert client.get("/api/v1/admin/summary", headers=admin).json()["listings_with_pending_changes"] == 1
    notes = client.get("/api/v1/notifications/my?unread_only=true", headers=admin).json()
    assert any(n["category"] == "listing_changes" and n["boarding_house_id"] == house_id for n in notes)

    assert client.post(f"/api/v1/admin/listings/{house_id}/changes/approve", headers=admin).status_code == 200
    assert client.get("/api/v1/admin/summary", headers=admin).json()["listings_with_pending_changes"] == 0
    notes = client.get("/api/v1/notifications/my", headers=admin).json()
    assert all(n["read_at"] is not None for n in notes if n["boarding_house_id"] == house_id)


def test_rejected_changes_keep_approved_version_and_remove_new_photos(client, monkeypatch, tmp_path):
    from app.config import settings
    monkeypatch.setattr(settings, "upload_dir", tmp_path)
    owner_headers, listing = setup_owner_listing(client)
    house_id = listing["id"]
    admin = create_test_admin(client)
    client.patch(f"/api/v1/admin/listings/{house_id}/status", headers=admin, json={"status": "Approved"})
    client.patch(f"/api/v1/boarding-houses/{house_id}", headers=owner_headers, json={"latitude": 9.2, "longitude": 125.6})
    client.post(f"/api/v1/boarding-houses/{house_id}/images", headers=owner_headers, files={"file": PNG})
    assert client.post(f"/api/v1/admin/listings/{house_id}/changes/reject", headers=admin, json={}).status_code == 422
    rejected = client.post(f"/api/v1/admin/listings/{house_id}/changes/reject", headers=admin,
                           json={"reason": "The new pin is in the river."})
    assert rejected.status_code == 200
    assert rejected.json()["latitude"] == 9.12301 and rejected.json()["images"] == []
    assert not list(tmp_path.rglob("*.png"))


def test_photo_order_cover_replace_and_ownership(client, monkeypatch, tmp_path):
    from app.config import settings
    monkeypatch.setattr(settings, "upload_dir", tmp_path)
    owner_headers, listing = setup_owner_listing(client, status="Draft")
    house_id = listing["id"]
    ids = []
    for _ in range(3):
        ids.append(client.post(f"/api/v1/boarding-houses/{house_id}/images", headers=owner_headers,
                               files={"file": PNG}, data={"kind": "room", "caption": "Bedroom"}).json()["images"][-1]["id"])
    reordered = client.patch(f"/api/v1/boarding-houses/{house_id}/images/order", headers=owner_headers,
                             json={"image_ids": [ids[2], ids[0], ids[1]]})
    assert reordered.status_code == 200
    assert [image["id"] for image in reordered.json()["images"]] == [ids[2], ids[0], ids[1]]
    assert reordered.json()["cover_image_url"] == reordered.json()["images"][0]["url"]
    assert client.patch(f"/api/v1/boarding-houses/{house_id}/images/order", headers=owner_headers,
                        json={"image_ids": [ids[0]]}).status_code == 422
    old_url = reordered.json()["images"][1]["url"]
    replaced = client.put(f"/api/v1/boarding-houses/{house_id}/images/{ids[0]}", headers=owner_headers, files={"file": PNG})
    assert replaced.status_code == 200
    assert replaced.json()["images"][1]["url"] != old_url
    assert len(list(tmp_path.rglob("*.png"))) == 3  # the replaced file was removed

    # Test 12: another owner cannot touch this listing or its photos.
    other = auth(register(client, role="owner", username="intruder", email="intruder@example.com"))
    assert client.patch(f"/api/v1/boarding-houses/{house_id}", headers=other, json={"name": "Hijacked"}).status_code == 403
    assert client.delete(f"/api/v1/boarding-houses/{house_id}/images/{ids[0]}", headers=other).status_code == 403
    assert client.patch(f"/api/v1/boarding-houses/{house_id}/images/order", headers=other,
                        json={"image_ids": ids}).status_code == 403
    renter = auth(register(client, username="renter_x", email="renter-x@example.com"))
    assert client.patch(f"/api/v1/boarding-houses/{house_id}", headers=renter, json={"name": "Hijacked"}).status_code == 403


def test_suspended_listing_cannot_be_resumed_by_owner_but_paused_one_can(client):
    owner_headers, listing = setup_owner_listing(client)
    house_id = listing["id"]
    admin = create_test_admin(client)
    client.patch(f"/api/v1/admin/listings/{house_id}/status", headers=admin, json={"status": "Approved"})
    paused = client.patch(f"/api/v1/boarding-houses/{house_id}", headers=owner_headers, json={"status": "Unavailable"})
    assert paused.json()["status"] == "Unavailable"
    assert client.get(f"/api/v1/boarding-houses/{house_id}").status_code == 404
    assert client.patch(f"/api/v1/boarding-houses/{house_id}", headers=owner_headers,
                        json={"status": "Approved"}).json()["status"] == "Approved"
    client.patch(f"/api/v1/admin/listings/{house_id}/status", headers=admin,
                 json={"status": "Suspended", "reason": "Reported as fake."})
    resumed = client.patch(f"/api/v1/boarding-houses/{house_id}", headers=owner_headers, json={"status": "Approved"})
    assert resumed.status_code == 403
    # A brand-new pending listing can never be self-approved.
    _, second = None, client.post("/api/v1/boarding-houses", headers=owner_headers, json=structured_listing(name="Second Place")).json()
    assert client.patch(f"/api/v1/boarding-houses/{second['id']}", headers=owner_headers,
                        json={"status": "Approved"}).status_code == 403


def _approved_listings_for_search(client):
    owner = auth(register(client, role="owner", username="search_owner", email="search-owner@example.com"))
    admin = create_test_admin(client)
    specs = [
        ("Legacy Ladies", {"room_type": "Domitory", "price": 1500, "available_rooms": 3}),  # typo kept from real data
        ("Bed Spacer Place", {"room_type": "Bed spacer", "price": 1000, "available_rooms": 2}),
        ("Solo Suites", {"rooms": [{"room_type": "Single Room", "available_units": 2, "monthly_price": 4000}]}),
        ("Family Apartment", {"property_type": "Apartment", "rooms": [{"room_type": "Family Room", "available_units": 1, "monthly_price": 8000}]}),
        ("Dorm Beds Central", {"rooms": [{"room_type": "Dormitory Bed", "available_units": 0, "total_units": 10, "monthly_price": 900}]}),
    ]
    ids = {}
    for name, extra in specs:
        payload = {"name": name, "location": "Cabadbaran City", "latitude": 9.12, "longitude": 125.53, **extra}
        if name == "Legacy Ladies":
            payload["gender_policy"] = "Female Only"
        created = client.post("/api/v1/boarding-houses", headers=owner, json=payload)
        assert created.status_code == 201, created.text
        ids[name] = created.json()["id"]
        client.patch(f"/api/v1/admin/listings/{ids[name]}/status", headers=admin, json={"status": "Approved"})
    return ids


def names(response):
    assert response.status_code == 200, response.text
    return [row["name"] for row in response.json()]


def test_smart_search_understands_dormitory_bedspace_and_private_room(client):
    _approved_listings_for_search(client)
    # Test 6: "Dormitory" and its variants find the misspelled legacy room type too.
    for query in ("Dormitory", "dorm", "DORM ROOM", "dormitories"):
        found = names(client.get("/api/v1/boarding-houses", params={"q": query}))
        assert {"Legacy Ladies", "Dorm Beds Central"} <= set(found), query
        assert "Solo Suites" not in found
    # Test 7: "bedspace" finds bed-spacer and dormitory-bed listings.
    found = names(client.get("/api/v1/boarding-houses", params={"q": "bedspace"}))
    assert set(found) == {"Bed Spacer Place", "Dorm Beds Central"}
    found = names(client.get("/api/v1/boarding-houses", params={"q": "private room"}))
    assert found[0] == "Solo Suites"
    assert "Bed Spacer Place" not in found
    assert names(client.get("/api/v1/boarding-houses", params={"q": "ladies dorm"})) == ["Legacy Ladies"]
    # "Private bathroom" is a facility, not a private room: it must not match room types,
    # and a private-room search must not match a listing just because of its bathroom.
    owner = login_headers(client, "search_owner", "correct-horse-battery")
    shared_bath = client.post("/api/v1/boarding-houses", headers=owner, json={
        "name": "Bath House", "location": "Cabadbaran City", "latitude": 9.1, "longitude": 125.5,
        "rooms": [{"room_type": "Shared Room", "available_units": 1, "monthly_price": 1800}],
        "features": {"bathroom": [{"value": "Private Bathroom"}]}}).json()
    admin = login_headers(client, "test_admin", "admin-test-password")
    client.patch(f"/api/v1/admin/listings/{shared_bath['id']}/status", headers=admin, json={"status": "Approved"})
    assert "Bath House" not in names(client.get("/api/v1/boarding-houses", params={"q": "private room"}))
    assert names(client.get("/api/v1/boarding-houses", params={"q": "private bathroom"})) == ["Bath House"]
    assert names(client.get("/api/v1/boarding-houses", params={"q": "apartment"})) == ["Family Apartment"]
    # Test 14: empty results are an empty list, not an error.
    assert names(client.get("/api/v1/boarding-houses", params={"q": "swimming pool"})) == []


def test_structured_filters_combine_with_search(client):
    _approved_listings_for_search(client)
    assert set(names(client.get("/api/v1/boarding-houses", params={"room_type": "Dormitory Bed"}))) == {"Legacy Ladies", "Dorm Beds Central"}
    assert names(client.get("/api/v1/boarding-houses", params={"q": "dorm", "available_only": True})) == ["Legacy Ladies"]
    assert names(client.get("/api/v1/boarding-houses", params={"q": "dorm", "max_price": 1000})) == ["Dorm Beds Central"]
    assert names(client.get("/api/v1/boarding-houses", params={"property_type": "Apartment"})) == ["Family Apartment"]
    assert names(client.get("/api/v1/boarding-houses", params={"gender_policy": "Female Only"})) == ["Legacy Ladies"]
    near = client.get("/api/v1/boarding-houses", params={"near_lat": 9.12, "near_lng": 125.53, "radius_km": 1}).json()
    assert len(near) == 5 and near[0]["distance_km"] == 0
    assert client.get("/api/v1/boarding-houses", params={"near_lat": 9.12}).status_code == 422
    assert client.get("/api/v1/boarding-houses", params={"min_price": 5, "max_price": 1}).status_code == 422
    options = client.get("/api/v1/listing-options").json()
    assert any(option["label"] == "Dormitory Bed" and option["key"] == "dormitory" for option in options["room_types"])
    assert "Poblacion 1" in options["barangays"]


def test_knn_recommendations_use_structured_room_types(client):
    ids = _approved_listings_for_search(client)
    renter = auth(register(client, username="knn_renter", email="knn-renter@example.com"))
    rows = client.get("/api/v1/recommendations", params={"room_type": "Dormitory Bed"}, headers=renter).json()
    assert "KNN similarity" in rows[0]["match_reasons"][-1]
    # Available dorm listing first; the full dorm listing is ranked after available ones.
    assert rows[0]["id"] == ids["Legacy Ladies"]
    assert any("Room type matches" in reason for reason in rows[0]["match_reasons"])


def test_inquiries_identify_listing_room_unread_counts_and_privacy(client):
    owner_headers, listing = setup_owner_listing(client)
    house_id = listing["id"]
    admin = create_test_admin(client)
    client.patch(f"/api/v1/admin/listings/{house_id}/status", headers=admin, json={"status": "Approved"})
    second = client.post("/api/v1/boarding-houses", headers=owner_headers, json=structured_listing(name="Hilltop House")).json()
    client.patch(f"/api/v1/admin/listings/{second['id']}/status", headers=admin, json={"status": "Approved"})
    renter = auth(register(client, username="inq_renter", email="inq-renter@example.com"))
    room = listing["rooms"][1]

    # Test 8: the inquiry stores the listing and room type as real relationships.
    sent = client.post(f"/api/v1/boarding-houses/{house_id}/inquiries", headers=renter,
                       json={"message": "Is the private room free next month?", "room_id": room["id"]})
    assert sent.status_code == 201, sent.text
    inquiry = sent.json()
    assert inquiry["boarding_house_id"] == house_id and inquiry["room_type"] == "Private Room"
    assert inquiry["house_name"] == "Riverside Dormitory" and inquiry["status_label"] == "New"
    dup = client.post(f"/api/v1/boarding-houses/{house_id}/inquiries", headers=renter, json={"message": "Hello again"})
    assert dup.status_code == 409 and dup.json()["detail"]["inquiry_id"] == inquiry["id"]
    wrong_room = client.post(f"/api/v1/boarding-houses/{second['id']}/inquiries", headers=renter,
                             json={"message": "Hi", "room_id": room["id"]})
    assert wrong_room.status_code == 422

    # Test 9: counts per listing come from inquiry records.
    counts = {row["house_name"]: row for row in client.get("/api/v1/owners/me/inquiry-counts", headers=owner_headers).json()}
    assert counts["Riverside Dormitory"]["unread"] == 1 and counts["Hilltop House"]["unread"] == 0
    mine = client.get("/api/v1/owners/me/boarding-houses", headers=owner_headers).json()
    assert {row["name"]: row["unread_inquiries"] for row in mine} == {"Riverside Dormitory": 1, "Hilltop House": 0}
    filtered = client.get("/api/v1/owners/me/inquiries", params={"boarding_house_id": second["id"]}, headers=owner_headers).json()
    assert filtered == []
    owner_notes = client.get("/api/v1/notifications/my", headers=owner_headers).json()
    assert any(n["category"] == "inquiry" and n["inquiry_id"] == inquiry["id"] for n in owner_notes)

    # Privacy: other owners and renters cannot read the conversation.
    other_owner = auth(register(client, role="owner", username="nosy_owner", email="nosy-owner@example.com"))
    other_renter = auth(register(client, username="nosy_renter", email="nosy-renter@example.com"))
    assert client.get(f"/api/v1/inquiries/{inquiry['id']}", headers=other_owner).status_code == 403
    assert client.get(f"/api/v1/inquiries/{inquiry['id']}", headers=other_renter).status_code == 403
    assert client.post(f"/api/v1/inquiries/{inquiry['id']}/messages", headers=other_renter, json={"message": "hi"}).status_code == 403

    # Test 10: the owner replies; the renter sees it and the thread continues.
    read = client.patch(f"/api/v1/inquiries/{inquiry['id']}/read", headers=owner_headers)
    assert read.json()["unread"] is False
    reply = client.post(f"/api/v1/inquiries/{inquiry['id']}/messages", headers=owner_headers, json={"message": "Yes, from the 1st."})
    assert reply.status_code == 201 and reply.json()["status"] == "answered"
    renter_view = client.get("/api/v1/users/me/inquiries", headers=renter).json()[0]
    assert renter_view["unread"] is True and renter_view["response"] == "Yes, from the 1st."
    followup = client.post(f"/api/v1/inquiries/{inquiry['id']}/messages", headers=renter, json={"message": "Great, can I visit?"})
    assert [m["message"] for m in followup.json()["messages"]] == [
        "Is the private room free next month?", "Yes, from the 1st.", "Great, can I visit?"]
    accepted = client.patch(f"/api/v1/inquiries/{inquiry['id']}/status", headers=owner_headers,
                            json={"status": "accepted", "note": "See you Saturday."})
    assert accepted.json()["status_label"] == "Accepted"
    assert client.patch(f"/api/v1/inquiries/{inquiry['id']}/status", headers=renter, json={"status": "accepted"}).status_code == 403
    cancelled = client.patch(f"/api/v1/inquiries/{inquiry['id']}/status", headers=renter, json={"status": "cancelled"})
    assert cancelled.json()["status"] == "cancelled"
    assert client.post(f"/api/v1/inquiries/{inquiry['id']}/messages", headers=renter, json={"message": "?"}).status_code == 409
    # After the conversation ends, the renter can start a new inquiry.
    assert client.post(f"/api/v1/boarding-houses/{house_id}/inquiries", headers=renter, json={"message": "New question"}).status_code == 201


def test_full_room_type_cannot_receive_inquiries_and_notifications_can_be_cleared(client):
    owner_headers, listing = setup_owner_listing(client, rooms=[
        {"room_type": "Single Room", "total_units": 2, "available_units": 0, "monthly_price": 2500},
        {"room_type": "Shared Room", "total_units": 4, "available_units": 2, "monthly_price": 1500},
    ])
    admin = create_test_admin(client)
    client.patch(f"/api/v1/admin/listings/{listing['id']}/status", headers=admin, json={"status": "Approved"})
    renter = auth(register(client, username="full_renter2", email="full-renter2@example.com"))
    full_room = listing["rooms"][0]
    assert full_room["availability_status"] == "Full"
    response = client.post(f"/api/v1/boarding-houses/{listing['id']}/inquiries", headers=renter,
                           json={"message": "Any single room?", "room_id": full_room["id"]})
    assert response.status_code == 409
    quick = client.patch(f"/api/v1/boarding-houses/{listing['id']}/availability", headers=owner_headers,
                         json={"rooms": [{"id": full_room["id"], "available_units": 1}]})
    assert quick.status_code == 200 and quick.json()["available_rooms"] == 3
    assert quick.json()["availability_confirmed_at"] is not None
    too_many = client.patch(f"/api/v1/boarding-houses/{listing['id']}/availability", headers=owner_headers,
                            json={"rooms": [{"id": full_room["id"], "available_units": 5}]})
    assert too_many.status_code == 422
    assert client.get("/api/v1/notifications/unread-count", headers=owner_headers).json()["unread"] >= 1
    client.patch("/api/v1/notifications/read-all", headers=owner_headers)
    assert client.get("/api/v1/notifications/unread-count", headers=owner_headers).json()["unread"] == 0


def test_listing_report_links_to_the_boarding_house(client):
    _, listing = setup_owner_listing(client)
    admin = create_test_admin(client)
    client.patch(f"/api/v1/admin/listings/{listing['id']}/status", headers=admin, json={"status": "Approved"})
    renter = auth(register(client, username="reporter", email="reporter@example.com"))
    created = client.post("/api/v1/reports", headers=renter, data={
        "category": "Incorrect Property Information", "subject": "Wrong price",
        "description": "The price shown is lower than what the owner asked.", "boarding_house_id": str(listing["id"]),
    })
    assert created.status_code == 201, created.text
    assert created.json()["boarding_house_name"] == "Riverside Dormitory"


def test_resaving_an_unchanged_live_listing_does_not_trigger_review(client):
    owner_headers, listing = setup_owner_listing(client)
    admin = create_test_admin(client)
    client.patch(f"/api/v1/admin/listings/{listing['id']}/status", headers=admin, json={"status": "Approved"})
    current = client.get("/api/v1/owners/me/boarding-houses", headers=owner_headers).json()[0]
    # The edit form sends every field back, with amounts as numbers rather than "15.00".
    payload = {key: current[key] for key in (
        "name", "location", "barangay", "property_type", "description", "contact_number", "gender_policy",
        "latitude", "longitude", "landmark", "contact_person", "contact_email", "other_charges", "deposit_terms")}
    payload["rooms"] = [{**room, "monthly_price": float(room["monthly_price"])} for room in current["rooms"]]
    payload["features"] = {cat: [{**f, "amount": float(f["amount"]) if f["amount"] else None} for f in items]
                           for cat, items in current["features"].items()}
    payload["security_deposit"] = 1500
    saved = client.patch(f"/api/v1/boarding-houses/{listing['id']}", headers=owner_headers, json=payload)
    assert saved.status_code == 200, saved.text
    assert saved.json()["save_result"] == "saved"
    assert saved.json()["has_pending_changes"] is False
