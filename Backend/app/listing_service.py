"""Listing business rules: structured edits, the change-review policy, search, and output.

Moderation policy for owner edits
---------------------------------
* Draft, Pending, and Rejected listings are not public, so edits apply immediately. Editing
  a Rejected listing returns it to Pending review.
* Approved (and owner-paused Unavailable or admin-Suspended) listings are public or were
  public. Edits that renters rely on day to day apply immediately because owners must keep
  them current: room availability, prices, and charges. Everything else (name, address,
  location pin, descriptions, room-type structure, amenities, rules, policies, contact
  details, and new photos) is staged in ``pending_changes`` and stays invisible to renters
  until an administrator approves it. The previously approved version stays visible.
"""

from __future__ import annotations

from datetime import datetime, timezone
from decimal import Decimal
import math
from typing import Any

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from .models import BoardingHouse, HouseImage, Inquiry, ListingFeature, ListingRoom, Notification, User
from .schemas import FeatureOut, HouseOut, ImageOut, RoomOut
from .vocabulary import (
    AMBIGUOUS_WORDS, FEATURE_OPTIONS, PUBLIC_LISTING_STATUSES, STATUS_APPROVED, STATUS_DRAFT, STATUS_PENDING,
    STATUS_REJECTED, STATUS_SUSPENDED, STATUS_UNAVAILABLE, build_search_fields, keys_for_label,
    normalize_status, normalize_text, parse_query, primary_room_key, room_unit,
)

LIVE_STATUSES = {*PUBLIC_LISTING_STATUSES, STATUS_UNAVAILABLE, STATUS_SUSPENDED}
# Inquiries still awaiting an outcome; closed, declined, and cancelled ones are finished.
ACTIVE_INQUIRY_STATUSES = ("open", "answered", "accepted")
INQUIRY_STATUS_LABELS = {
    "open": "New", "answered": "Responded", "accepted": "Accepted", "declined": "Declined",
    "closed": "Closed", "cancelled": "Cancelled",
}
SCALAR_FIELDS = (
    "name", "location", "description", "rules", "curfew_details", "gender_policy", "deposit_terms",
    "campus_distance_km", "latitude", "longitude", "property_type", "management_type", "barangay",
    "landmark", "contact_person", "contact_number", "contact_email", "weekly_rent", "daily_rent",
    "security_deposit", "advance_payment", "other_charges", "price", "available_rooms", "room_type",
)
DECIMAL_FIELDS = {"price", "weekly_rent", "daily_rent", "security_deposit", "advance_payment", "campus_distance_km"}
# Changes on a live listing that apply without review (pricing and availability).
IMMEDIATE_FIELDS = {"price", "available_rooms", "weekly_rent", "daily_rent", "security_deposit",
                    "advance_payment", "other_charges"}
LEGACY_FEATURE_COLUMNS = {"amenities": "amenity", "safety_features": "safety", "utility_details": "utility"}
ROOM_STRUCTURE_FIELDS = ("room_type", "total_units", "max_occupants", "bed_arrangement", "bathroom_arrangement")
FIELD_LABELS = {
    "name": "Name", "location": "Address", "description": "Description", "rules": "House rules (notes)",
    "curfew_details": "Curfew details", "gender_policy": "Gender policy", "deposit_terms": "Payment terms",
    "campus_distance_km": "Distance to campus", "latitude": "Map location", "longitude": "Map location",
    "property_type": "Property type", "management_type": "Management", "barangay": "Barangay",
    "landmark": "Landmark", "contact_person": "Contact person", "contact_number": "Contact number",
    "contact_email": "Contact email", "rooms": "Room types", "features": "Facilities and rules",
    "room_type": "Room type",
}


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _dec(value: Any) -> Decimal | None:
    if value is None or value == "":
        return None
    return Decimal(str(value))


def _same(a: Any, b: Any) -> bool:
    if isinstance(a, (Decimal, float, int)) or isinstance(b, (Decimal, float, int)):
        try:
            return (a is None and b is None) or (a is not None and b is not None and Decimal(str(a)) == Decimal(str(b)))
        except Exception:  # noqa: BLE001 - comparison of unexpected types
            return False
    return (a or "") == (b or "")


# ------------------------------------------------------------------ serialization helpers

def room_dict(room: ListingRoom) -> dict:
    return {
        "id": room.id, "room_type": room.room_type, "total_units": room.total_units,
        "available_units": room.available_units, "max_occupants": room.max_occupants,
        "monthly_price": str(room.monthly_price) if room.monthly_price is not None else None,
        "bed_arrangement": room.bed_arrangement, "bathroom_arrangement": room.bathroom_arrangement,
        "availability_status": room.availability_status,
    }


def features_dict(house: BoardingHouse) -> dict[str, list[dict]]:
    result: dict[str, list[dict]] = {}
    for feature in house.features:
        result.setdefault(feature.category, []).append({
            "value": feature.value, "details": feature.details,
            "amount": str(feature.amount) if feature.amount is not None else None,
        })
    return result


def _money_key(value: Any) -> str:
    amount = _dec(value)
    return "" if amount is None else f"{amount:.2f}"


def _feature_signature(items: list[dict]) -> list[tuple]:
    return sorted((normalize_text(i.get("value")), (i.get("details") or "").strip(), _money_key(i.get("amount"))) for i in items)


def _room_structure(rooms: list[dict]) -> list[tuple]:
    return sorted(tuple(str(room.get(field) or "").strip().casefold() for field in ROOM_STRUCTURE_FIELDS) for room in rooms)


# ------------------------------------------------------------------ applying edits

def _derive_availability_status(requested: str | None, available: int) -> str:
    if requested == "Not Available":
        return requested
    if available <= 0:
        return "Full"
    return requested if requested in ("Available", "Limited") else "Available"


def set_rooms(house: BoardingHouse, rooms: list[dict], db: Session) -> None:
    existing_by_id = {room.id: room for room in house.rooms}
    existing_by_type = {room.room_type.casefold(): room for room in house.rooms}
    kept: list[ListingRoom] = []
    for order, data in enumerate(rooms):
        room = existing_by_id.get(data.get("id")) if data.get("id") else None
        room = room or existing_by_type.get(str(data["room_type"]).casefold())
        if room is None or room in kept:
            room = ListingRoom(boarding_house=house)
            db.add(room)
        room.room_type = data["room_type"]
        room.unit = room_unit(data["room_type"])
        room.total_units = data.get("total_units")
        room.available_units = int(data.get("available_units") or 0)
        room.max_occupants = data.get("max_occupants")
        room.monthly_price = _dec(data.get("monthly_price"))
        room.bed_arrangement = (data.get("bed_arrangement") or "").strip()
        room.bathroom_arrangement = (data.get("bathroom_arrangement") or "").strip()
        room.availability_status = _derive_availability_status(data.get("availability_status"), room.available_units)
        room.sort_order = order
        kept.append(room)
    for room in list(house.rooms):
        if room not in kept:
            house.rooms.remove(room)
            db.delete(room)


def set_features(house: BoardingHouse, features: dict[str, list[dict]], db: Session) -> None:
    for category, items in features.items():
        known = {option.casefold() for option in FEATURE_OPTIONS.get(category, [])}
        current = {f.value.casefold(): f for f in house.features if f.category == category}
        wanted = {}
        for item in items:
            value = " ".join(str(item["value"]).split())[:80]
            if value:
                wanted[value.casefold()] = (value, item)
        for key, feature in current.items():
            if key not in wanted:
                house.features.remove(feature)
                db.delete(feature)
        for key, (value, item) in wanted.items():
            feature = current.get(key)
            if feature is None:
                feature = ListingFeature(boarding_house=house, category=category, value=value)
                db.add(feature)
            feature.value = value
            feature.details = (item.get("details") or "").strip()[:300]
            feature.amount = _dec(item.get("amount"))
            feature.is_custom = key not in known


def _legacy_to_structured(house: BoardingHouse, changes: dict) -> dict:
    """Translate fields sent by older clients into the structured representation."""
    changes = dict(changes)
    if "features" not in changes:
        legacy = {LEGACY_FEATURE_COLUMNS[k]: changes[k] for k in LEGACY_FEATURE_COLUMNS if k in changes and changes[k] is not None}
        if legacy:
            current = features_dict(house)
            features = {}
            for category, values in legacy.items():
                existing = {i["value"].casefold(): i for i in current.get(category, [])}
                items = [existing.get(v.strip().casefold(), {"value": v.strip()}) for v in values if v.strip()]
                if category == "amenity":
                    # Legacy amenity lists also carried bathroom items.
                    bathroom = {o.casefold() for o in FEATURE_OPTIONS["bathroom"]}
                    features["bathroom"] = [i for i in items if i["value"].casefold() in bathroom]
                    items = [i for i in items if i["value"].casefold() not in bathroom]
                features[category] = items
            changes["features"] = features
    for key in LEGACY_FEATURE_COLUMNS:
        changes.pop(key, None)
    if "rooms" not in changes and any(k in changes for k in ("room_type", "available_rooms", "price")):
        if len(house.rooms) > 1 and ("room_type" in changes or "available_rooms" in changes):
            changes["_legacy_multi_room"] = True
        else:
            current = room_dict(house.rooms[0]) if house.rooms else None
            room_type = changes.get("room_type") or (current or {}).get("room_type") or house.room_type
            if room_type and room_type.casefold() != "not specified":
                room = current or {"room_type": room_type}
                room = {**room, "room_type": room_type}
                if "available_rooms" in changes and changes["available_rooms"] is not None:
                    room["available_units"] = changes["available_rooms"]
                    if room.get("total_units") is not None and room["available_units"] > room["total_units"]:
                        room["total_units"] = room["available_units"]
                elif current is None:
                    room["available_units"] = house.available_rooms or 0
                if "price" in changes and changes["price"] is not None:
                    room["monthly_price"] = str(changes["price"])
                elif current is None:
                    room["monthly_price"] = str(house.price) if house.price else None
                room["availability_status"] = None
                changes["rooms"] = [room]
    return changes


def apply_direct(house: BoardingHouse, changes: dict, db: Session) -> None:
    """Apply already-validated changes to the live columns and structured tables."""
    if changes.get("_legacy_multi_room"):
        from fastapi import HTTPException
        raise HTTPException(status_code=422, detail="This listing has several room types. Update availability per room type instead.")
    for field in SCALAR_FIELDS:
        if field in changes and field not in ("price", "available_rooms", "room_type"):
            value = changes[field]
            if field in DECIMAL_FIELDS:
                value = _dec(value)
            elif value is None and field not in ("latitude", "longitude"):
                value = ""
            setattr(house, field, value)
    if "rooms" in changes and changes["rooms"] is not None:
        set_rooms(house, changes["rooms"], db)
    if "features" in changes and changes["features"] is not None:
        set_features(house, changes["features"], db)
    if not house.rooms:
        # Listings without structured rooms keep using the legacy single-value columns.
        for field in ("price", "available_rooms", "room_type"):
            if field in changes and changes[field] is not None:
                setattr(house, field, _dec(changes[field]) if field == "price" else changes[field])
    sync_derived(house)
    house.updated_at = utcnow()


def sync_derived(house: BoardingHouse) -> None:
    """Keep legacy columns, aggregate price/availability, and search fields consistent."""
    by_category: dict[str, list[str]] = {}
    for feature in house.features:
        by_category.setdefault(feature.category, []).append(feature.value)
    house.amenities = ",".join(by_category.get("amenity", []) + by_category.get("bathroom", []))
    house.safety_features = ",".join(by_category.get("safety", []))
    house.utility_details = ",".join(by_category.get("utility", []))
    if house.rooms:
        house.room_type = house.rooms[0].room_type[:40]
        house.available_rooms = sum(max(room.available_units, 0) for room in house.rooms
                                    if room.availability_status != "Not Available")
        prices = [room.monthly_price for room in house.rooms if room.monthly_price is not None]
        if prices:
            house.price = min(prices)
    if house.price is None:
        house.price = Decimal("0")
    house.search_text, house.type_keys = build_search_fields(
        name=house.name, property_type=house.property_type or "",
        room_types=[room.room_type for room in house.rooms] or ([house.room_type] if house.room_type else []),
        gender_policy=house.gender_policy or "",
        text_parts=[house.location, house.barangay, house.landmark, house.description, house.rules,
                    house.curfew_details, house.deposit_terms, house.other_charges,
                    *[f"{f.value} {f.details}" for f in house.features]],
    )


def split_live_changes(house: BoardingHouse, changes: dict) -> tuple[dict, dict]:
    """Split owner edits of a live listing into (apply now, needs review)."""
    immediate: dict = {}
    review: dict = {}
    for key, value in changes.items():
        if key.startswith("_"):
            immediate[key] = value
        elif key in IMMEDIATE_FIELDS:
            immediate[key] = value
        elif key == "rooms":
            current = [room_dict(room) for room in house.rooms]
            if value is not None and _room_structure(value) == _room_structure(current):
                immediate["rooms"] = value
            elif value is not None:
                review["rooms"] = value
        elif key == "features":
            current = features_dict(house)
            changed = {cat: items for cat, items in (value or {}).items()
                       if _feature_signature(items) != _feature_signature(current.get(cat, []))}
            if changed:
                review["features"] = changed
        elif key in SCALAR_FIELDS:
            if not _same(getattr(house, key), value):
                review[key] = value
        else:
            review[key] = value
    if "latitude" in review or "longitude" in review:
        review["latitude"] = changes.get("latitude")
        review["longitude"] = changes.get("longitude")
    return immediate, review


def stage_review_changes(house: BoardingHouse, review: dict) -> None:
    pending = dict(house.pending_changes or {})
    pending.update(review)
    # Drop staged values that the owner changed back to the approved version.
    for key in list(pending):
        if key in SCALAR_FIELDS and _same(getattr(house, key), pending[key]):
            pending.pop(key)
        elif key == "features":
            current = features_dict(house)
            pending["features"] = {c: i for c, i in pending["features"].items()
                                   if _feature_signature(i) != _feature_signature(current.get(c, []))}
            if not pending["features"]:
                pending.pop(key)
        elif key == "rooms" and _room_structure(pending["rooms"]) == _room_structure([room_dict(r) for r in house.rooms]):
            pending.pop(key)
    if "latitude" in pending and "longitude" not in pending:
        pending["longitude"] = float(house.longitude) if house.longitude is not None else None
    if "longitude" in pending and "latitude" not in pending:
        pending["latitude"] = float(house.latitude) if house.latitude is not None else None
    house.pending_changes = pending or None
    house.pending_changes_submitted_at = utcnow() if pending else None


def describe_pending(changes: dict | None) -> list[str]:
    if not changes:
        return []
    labels = []
    for key in changes:
        label = FIELD_LABELS.get(key, key.replace("_", " ").capitalize())
        if label not in labels:
            labels.append(label)
    return labels


def submission_problems(house: BoardingHouse) -> list[str]:
    problems = []
    if not house.name or len(house.name.strip()) < 2:
        problems.append("Add the boarding house name.")
    if not house.location or len(house.location.strip()) < 2:
        problems.append("Add the complete address.")
    if not house.rooms and (not house.room_type or house.room_type.casefold() == "not specified"):
        problems.append("Add at least one room type.")
    if house.price is None or house.price <= 0:
        problems.append("Add a monthly price greater than zero.")
    if house.latitude is None or house.longitude is None:
        problems.append("Pin the exact location on the map.")
    return problems


def completeness(house: BoardingHouse) -> list[str]:
    notes = []
    if not house.images:
        notes.append("No photos yet. Listings with clear photos get more inquiries.")
    if house.latitude is None or house.longitude is None:
        notes.append("No map location. Renters cannot find this listing on the map.")
    if not house.rooms:
        notes.append("Room types are not itemized. Add each room type with its price and availability.")
    if not (house.contact_number or (house.owner.contact_number if house.owner else None)):
        notes.append("No contact number. Renters can only reach you through BoardMap inquiries.")
    if not house.barangay:
        notes.append("Barangay is not set.")
    if not (house.description or "").strip():
        notes.append("No description.")
    return notes


# ------------------------------------------------------------------ notifications

def notify(db: Session, recipient_id: int, title: str, message: str, *, category: str,
           boarding_house_id: int | None = None, inquiry_id: int | None = None, dedupe: bool = False) -> None:
    """Create an in-app notification. With dedupe, refresh an unread one for the same subject."""
    if dedupe:
        existing = db.scalar(select(Notification).where(
            Notification.recipient_id == recipient_id, Notification.category == category,
            Notification.read_at.is_(None),
            Notification.boarding_house_id.is_(None) if boarding_house_id is None else Notification.boarding_house_id == boarding_house_id,
            Notification.inquiry_id.is_(None) if inquiry_id is None else Notification.inquiry_id == inquiry_id,
        ))
        if existing is not None:
            existing.title, existing.message, existing.created_at = title[:120], message[:500], utcnow()
            return
    db.add(Notification(recipient_id=recipient_id, title=title[:120], message=message[:500], category=category,
                        boarding_house_id=boarding_house_id, inquiry_id=inquiry_id))


def has_changes_to_review(house: BoardingHouse) -> bool:
    """Staged owner edits or new photos on a live listing that an administrator has not reviewed yet."""
    return bool(house.pending_changes) or any(not image.approved for image in house.images)


def resolve_admin_notifications(db: Session, house_id: int, categories: tuple[str, ...]) -> None:
    """Mark the admins' review notifications for a listing as read once any admin has decided on it."""
    admin_ids = select(User.id).where(User.role == "admin")
    for note in db.scalars(select(Notification).where(
            Notification.boarding_house_id == house_id, Notification.category.in_(categories),
            Notification.recipient_id.in_(admin_ids), Notification.read_at.is_(None))).all():
        note.read_at = utcnow()


def notify_admins(db: Session, title: str, message: str, *, category: str, boarding_house_id: int | None = None) -> None:
    for admin_id in db.scalars(select(User.id).where(User.role == "admin")).all():
        notify(db, admin_id, title, message, category=category, boarding_house_id=boarding_house_id, dedupe=True)


# ------------------------------------------------------------------ output

def image_url(image: HouseImage) -> str:
    return f"/uploads/{image.relative_path}"


def house_out(row: BoardingHouse, *, private: bool = False, extra: dict | None = None) -> HouseOut:
    images = [image for image in row.images if private or image.approved]
    rooms = [
        RoomOut(id=room.id, room_type=room.room_type, room_key=primary_room_key(room.room_type), unit=room.unit,
                total_units=room.total_units, available_units=room.available_units, max_occupants=room.max_occupants,
                monthly_price=room.monthly_price, bed_arrangement=room.bed_arrangement,
                bathroom_arrangement=room.bathroom_arrangement, availability_status=room.availability_status)
        for room in row.rooms
    ]
    features: dict[str, list[FeatureOut]] = {}
    for feature in row.features:
        features.setdefault(feature.category, []).append(
            FeatureOut(value=feature.value, details=feature.details, amount=feature.amount, is_custom=feature.is_custom))
    prices = [room.monthly_price for room in row.rooms if room.monthly_price is not None]
    totals = [room.total_units for room in row.rooms]
    payload = dict(
        id=row.id, owner_id=row.owner_id, name=row.name, location=row.location, description=row.description,
        price=row.price, available_rooms=row.available_rooms, room_type=row.room_type,
        amenities=[x.strip() for x in (row.amenities or "").split(",") if x.strip()],
        rules=row.rules, curfew_details=row.curfew_details,
        safety_features=[x.strip() for x in (row.safety_features or "").split(",") if x.strip()],
        utility_details=[x.strip() for x in (row.utility_details or "").split(",") if x.strip()],
        gender_policy=row.gender_policy, deposit_terms=row.deposit_terms,
        campus_distance_km=row.campus_distance_km, status=normalize_status(row.status),
        rejection_reason=row.rejection_reason,
        latitude=float(row.latitude) if row.latitude is not None else None,
        longitude=float(row.longitude) if row.longitude is not None else None,
        created_at=row.created_at,
        image_urls=[image_url(image) for image in images],
        property_type=row.property_type or "Boarding House", management_type=row.management_type or "",
        barangay=row.barangay or "", landmark=row.landmark or "", contact_person=row.contact_person or "",
        contact_number=row.contact_number or (row.owner.contact_number if row.owner and row.owner.contact_number else ""),
        contact_email=row.contact_email or "",
        weekly_rent=row.weekly_rent, daily_rent=row.daily_rent, security_deposit=row.security_deposit,
        advance_payment=row.advance_payment, other_charges=row.other_charges or "",
        rooms=rooms, features=features,
        room_types=[room.room_type for room in row.rooms] or ([row.room_type] if row.room_type else []),
        type_keys=(row.type_keys or "").split(),
        images=[ImageOut(id=image.id, url=image_url(image), sort_order=image.sort_order, kind=image.kind,
                         caption=image.caption, approved=image.approved) for image in images],
        cover_image_url=image_url(images[0]) if images else None,
        min_price=min(prices) if prices else row.price,
        max_price=max(prices) if prices else row.price,
        total_units=sum(totals) if totals and all(t is not None for t in totals) else None,
        approved_at=row.approved_at, updated_at=row.updated_at or row.created_at,
        availability_confirmed_at=row.availability_confirmed_at,
        owner_name=row.owner.full_name if row.owner else None,
    )
    if private:
        payload.update(
            has_pending_changes=bool(row.pending_changes), pending_changes=row.pending_changes,
            pending_changes_submitted_at=row.pending_changes_submitted_at, completeness=completeness(row),
        )
    payload.update(extra or {})
    return HouseOut(**payload)


def inquiry_counts(db: Session, house_ids: list[int]) -> dict[int, tuple[int, int, int]]:
    """{house_id: (unread, open, total)} from inquiry records."""
    if not house_ids:
        return {}
    result = {house_id: [0, 0, 0] for house_id in house_ids}
    for house_id, unread, status in db.execute(
        select(Inquiry.boarding_house_id, Inquiry.owner_unread, Inquiry.status)
        .where(Inquiry.boarding_house_id.in_(house_ids))
    ).all():
        is_open = status in ACTIVE_INQUIRY_STATUSES
        result[house_id][2] += 1
        if unread and is_open:
            result[house_id][0] += 1
        if is_open:
            result[house_id][1] += 1
    return {k: tuple(v) for k, v in result.items()}


# ------------------------------------------------------------------ search

def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    radius = 6371.0
    d_lat, d_lon = math.radians(lat2 - lat1), math.radians(lon2 - lon1)
    a = math.sin(d_lat / 2) ** 2 + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(d_lon / 2) ** 2
    return radius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))


def listing_keys(row: BoardingHouse) -> set[str]:
    return set((row.type_keys or "").split())


def matches_room_type(row: BoardingHouse, requested: str) -> bool:
    key = primary_room_key(requested)
    if key:
        return key in listing_keys(row)
    wanted = normalize_text(requested)
    labels = [room.room_type for room in row.rooms] or [row.room_type]
    return any(normalize_text(label) == wanted for label in labels)


def query_score(row: BoardingHouse, query: str | None) -> float | None:
    """Relevance of a listing to a free-text query, or None when it does not match.

    Each synonym group and plain term must match somewhere (AND). Structured matches
    (room/property type) score higher than mentions in the name or description.
    """
    groups, terms = parse_query(query)
    if not groups and not terms:
        return 0.0
    keys = listing_keys(row)
    name = f" {normalize_text(row.name)} "
    text = row.search_text or ""
    score = 0.0
    for key, phrases in groups:
        # Single generic words ("private", "shared") also describe bathrooms and amenities,
        # so free-text fallback for those requires a full phrase such as "private room".
        text_phrases = [p for p in phrases if normalize_text(p) not in AMBIGUOUS_WORDS]
        if key in keys:
            score += 3
        elif any(f" {normalize_text(p)} " in name for p in phrases):
            score += 2
        elif any(f" {normalize_text(p)} " in text for p in text_phrases):
            score += 1
        else:
            return None
    for term in terms:
        if term in name:
            score += 2
        elif term in text:
            score += 1
        else:
            return None
    return score


def price_in_range(row: BoardingHouse, minimum: Decimal | None, maximum: Decimal | None) -> bool:
    prices = [room.monthly_price for room in row.rooms if room.monthly_price is not None] or [row.price]
    return any((minimum is None or p >= minimum) and (maximum is None or p <= maximum) for p in prices)


def feature_values(row: BoardingHouse) -> set[str]:
    return {normalize_text(f.value) for f in row.features} | {
        normalize_text(x) for x in (row.amenities or "").split(",") if x.strip()}


def is_public(row: BoardingHouse) -> bool:
    return row.status in PUBLIC_LISTING_STATUSES


def apply_admin_status(house: BoardingHouse, status: str) -> None:
    house.status = status
    if status == STATUS_APPROVED:
        house.approved_at = utcnow()
        for image in house.images:
            image.approved = True
    house.updated_at = utcnow()


__all__ = [
    "LIVE_STATUSES", "STATUS_DRAFT", "STATUS_PENDING", "STATUS_REJECTED", "STATUS_APPROVED",
    "STATUS_UNAVAILABLE", "STATUS_SUSPENDED", "apply_direct", "house_out", "split_live_changes",
    "stage_review_changes", "submission_problems", "keys_for_label",
]
