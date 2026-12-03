"""Listing vocabulary: predefined choices, canonical room-type keys, and search synonyms.

This module is the single source of truth for listing choices. The Flutter app reads
it from ``GET /api/v1/listing-options`` so form choices, filters, and Smart Search
use the same terms. Choices are starting points: every list accepts custom values.
"""

from __future__ import annotations

import re

# ---------------------------------------------------------------- listing status
STATUS_DRAFT = "Draft"
STATUS_PENDING = "Pending"
STATUS_APPROVED = "Approved"
STATUS_REJECTED = "Rejected"
# Paused by the owner after approval; the owner can resume it without review.
STATUS_UNAVAILABLE = "Unavailable"
# Hidden by an administrator; only an administrator can lift it.
STATUS_SUSPENDED = "Suspended"
LEGACY_ACTIVE = "Active"  # older rows; treated exactly like Approved

PUBLIC_LISTING_STATUSES = (LEGACY_ACTIVE, STATUS_APPROVED)
LISTING_STATUSES = (STATUS_DRAFT, STATUS_PENDING, STATUS_APPROVED, STATUS_REJECTED,
                    STATUS_UNAVAILABLE, STATUS_SUSPENDED)
CHANGES_PENDING_REVIEW = "Changes Pending Review"


def normalize_status(value: str | None) -> str:
    return STATUS_APPROVED if value == LEGACY_ACTIVE else (value or STATUS_PENDING)


# ---------------------------------------------------------------- predefined choices
PROPERTY_TYPES = [
    "Boarding House", "Dormitory", "Apartment", "Bedspace", "Shared Accommodation",
    "Room Rental", "Lodging House",
]

MANAGEMENT_TYPES = ["Owner-managed", "Caretaker-managed", "Family-managed", "Property manager"]

# label -> (primary key, unit). "bed" units count beds instead of rooms.
ROOM_TYPES: dict[str, tuple[str, str]] = {
    "Single Room": ("single", "room"),
    "Private Room": ("private", "room"),
    "Double Sharing": ("double", "room"),
    "Triple Sharing": ("triple", "room"),
    "Quadruple Sharing": ("quadruple", "room"),
    "Multiple Sharing": ("multiple", "room"),
    "Shared Room": ("shared", "room"),
    "Dormitory Bed": ("dormitory", "bed"),
    "Bedspace": ("bedspace", "bed"),
    "Studio-Type Room": ("studio", "room"),
    "Family Room": ("family", "room"),
}

BATHROOM_OPTIONS = [
    "Private Bathroom", "Shared Bathroom", "Private Toilet", "Shared Toilet",
    "Separate Bathroom and Toilet", "Hot Shower", "Shower", "Bidet",
]
AMENITY_OPTIONS = [
    "Wi-Fi", "Air Conditioning", "Electric Fan", "Bed", "Mattress", "Cabinet", "Study Table",
    "Chair", "Refrigerator", "Television", "Laundry Area", "Washing Machine", "Water Supply",
    "Drinking Water", "Kitchen", "Cooking Area", "Dining Area", "Common Area", "Balcony",
    "Parking", "CCTV", "Fire Extinguisher", "First Aid Kit", "Emergency Exit",
]
UTILITY_OPTIONS = [
    "Electricity Included", "Electricity Separately Metered", "Electricity Shared",
    "Water Included", "Water Separately Paid", "Water Shared",
    "Internet Included", "Internet Separately Paid", "LPG Included", "LPG Separately Paid",
]
# Utilities whose cost the renter pays separately; the form asks how they are charged.
UTILITIES_WITH_CHARGES = {
    "Electricity Separately Metered", "Electricity Shared", "Water Separately Paid",
    "Water Shared", "Internet Separately Paid", "LPG Separately Paid",
}
SAFETY_OPTIONS = [
    "CCTV", "Security Guard", "Gated Property", "Controlled Entry", "Individual Room Locks",
    "Fire Extinguisher", "Emergency Exit", "First Aid Kit", "Well-Lit Common Areas",
]
RULE_OPTIONS = [
    "Curfew", "No Curfew", "Visitors Allowed", "Visitors Not Allowed", "No Smoking",
    "No Alcohol", "No Pets", "Pets Allowed", "No Cooking Inside Rooms",
    "Cooking Allowed in Designated Areas", "Quiet Hours", "Cleanliness Requirements",
    "Advance Payment Required", "Security Deposit Required",
]
# Pairs that contradict each other; the API rejects a listing selecting both.
CONFLICTING_RULES = [
    ("Curfew", "No Curfew"), ("Visitors Allowed", "Visitors Not Allowed"),
    ("No Pets", "Pets Allowed"),
]
GENDER_POLICIES = ["Male Only", "Female Only", "Mixed Gender", "Family Only", "No Gender Restriction"]
ACCESSIBILITY_OPTIONS = [
    "Near CSU Cabadbaran Campus", "Near Schools", "Near Hospitals", "Near Markets",
    "Near Transportation", "Near Restaurants", "Near Government Offices",
    "Near Commercial Establishments", "Near Major Roads",
]
AVAILABILITY_STATUSES = ["Available", "Limited", "Full", "Not Available"]

# Barangays of Cabadbaran City, Agusan del Norte. "Other" remains available in the form.
BARANGAYS = [
    "Antonio Luna", "Bay-ang", "Bayabas", "Caasinan", "Cabinet", "Calamba", "Calibunan",
    "Comagascas", "Concepcion", "Del Pilar", "Katugasan", "Kauswagan", "La Union", "Mabini",
    "Mahaba", "Poblacion 1", "Poblacion 2", "Poblacion 3", "Poblacion 4", "Poblacion 5",
    "Poblacion 6", "Poblacion 7", "Poblacion 8", "Poblacion 9", "Poblacion 10", "Poblacion 11",
    "Poblacion 12", "Puting Bato", "Sanghan", "Soriano", "Tolosa",
]

FEATURE_CATEGORIES = ("amenity", "bathroom", "utility", "safety", "rule", "accessibility")
FEATURE_OPTIONS = {
    "amenity": AMENITY_OPTIONS,
    "bathroom": BATHROOM_OPTIONS,
    "utility": UTILITY_OPTIONS,
    "safety": SAFETY_OPTIONS,
    "rule": RULE_OPTIONS,
    "accessibility": ACCESSIBILITY_OPTIONS,
}

# ---------------------------------------------------------------- search synonyms
# Each group key maps to phrases that mean the same thing (including common misspellings
# already present in owner data, e.g. "Domitory"). Matching is case-insensitive.
SEARCH_GROUPS: dict[str, list[str]] = {
    "dormitory": ["dormitory", "dormitories", "dorm", "dorms", "dorm room", "domitory",
                  "dormitoy", "dormatory", "dormitory bed", "dorm bed"],
    "bedspace": ["bedspace", "bed space", "bed spacer", "bedspacer", "bed spacers",
                 "bed-space", "bedspaces", "dormitory bed", "dorm bed"],
    "shared": ["shared", "shared room", "sharing", "shared accommodation", "roommate",
               "roommates", "share room"],
    "private": ["private", "private room", "own room"],
    "single": ["single", "single room", "solo", "solo room"],
    "double": ["double", "double sharing", "double room", "2 sharing", "two sharing"],
    "triple": ["triple", "triple sharing", "3 sharing", "three sharing"],
    "quadruple": ["quadruple", "quadruple sharing", "4 sharing", "four sharing", "quad"],
    "multiple": ["multiple sharing"],
    "studio": ["studio", "studio type", "studio-type", "studio room", "studio-type room"],
    "family": ["family room", "family only"],
    "apartment": ["apartment", "apartments", "apt", "apartelle"],
    "female": ["female", "female only", "ladies", "lady", "girls", "women", "woman"],
    "male": ["male", "male only", "gents", "boys", "men"],
    "mixed": ["mixed", "mixed gender", "co-ed", "coed"],
    "wifi": ["wifi", "wi-fi", "wi fi", "internet"],
    "aircon": ["aircon", "air conditioning", "air conditioned", "air-conditioned", "airconditioned", "ac"],
}
# A listing tagged with the key on the left is also relevant to the keys on the right.
GROUP_IMPLIES: dict[str, set[str]] = {
    "single": {"private"},
    "studio": {"private"},
    "double": {"shared"},
    "triple": {"shared"},
    "quadruple": {"shared"},
    "multiple": {"shared"},
    "bedspace": {"shared"},
    "dormitory": {"shared"},
}
# Words that name a room type but also describe facilities ("private bathroom").
AMBIGUOUS_WORDS = {"private", "shared", "sharing", "single", "double", "triple", "family", "male", "female",
                   "mixed", "quad", "ac"}
STOP_WORDS = {"bh", "boarding", "house", "houses", "the", "for", "near", "in", "a", "an", "with", "and", "room", "rooms"}

_PHRASES = sorted(
    ((phrase, key) for key, phrases in SEARCH_GROUPS.items() for phrase in phrases),
    key=lambda item: -len(item[0]),
)


def normalize_text(value: str | None) -> str:
    return re.sub(r"[^a-z0-9]+", " ", (value or "").casefold()).strip()


def _contains_phrase(text: str, phrase: str) -> bool:
    normalized_phrase = normalize_text(phrase)
    return bool(normalized_phrase) and re.search(rf"(?<![a-z0-9]){re.escape(normalized_phrase)}(?![a-z0-9])", text) is not None


def keys_for_label(label: str | None) -> set[str]:
    """Canonical search keys for a room type, property type, or gender policy label."""
    text = normalize_text(label)
    if not text:
        return set()
    keys = {key for phrase, key in _PHRASES if _contains_phrase(text, phrase)}
    for key in list(keys):
        keys |= GROUP_IMPLIES.get(key, set())
    return keys


def primary_room_key(label: str | None) -> str | None:
    """The key a room-type filter uses; exact predefined labels map to their own key."""
    if not label:
        return None
    for option, (key, _unit) in ROOM_TYPES.items():
        if normalize_text(option) == normalize_text(label):
            return key
    keys = keys_for_label(label)
    # Prefer the most specific key when a custom label maps to several.
    for preferred in ("dormitory", "bedspace", "studio", "family", "single", "double", "triple",
                      "quadruple", "multiple", "private", "shared"):
        if preferred in keys:
            return preferred
    return None


def room_unit(label: str | None) -> str:
    for option, (_key, unit) in ROOM_TYPES.items():
        if normalize_text(option) == normalize_text(label):
            return unit
    return "bed" if keys_for_label(label) & {"bedspace"} else "room"


def parse_query(query: str | None) -> tuple[list[tuple[str, list[str]]], list[str]]:
    """Split a free-text query into synonym groups and remaining plain terms.

    Returns ``([(group_key, phrases)], [plain_terms])``. Every group and term must match
    (AND); a group matches when any of its phrases or its canonical key matches (OR).
    """
    tokens = normalize_text(query).split()
    phrase_set = {normalize_text(phrase) for phrase, _ in _PHRASES}
    phrase_starts = {phrase.split()[0] for phrase in phrase_set}
    kept, plain = [], []
    for index, token in enumerate(tokens):
        following = tokens[index + 1] if index + 1 < len(tokens) else None
        # "private bathroom" or "shared kitchen" describe facilities, not room types.
        if (token in AMBIGUOUS_WORDS and following and following not in STOP_WORDS
                and following not in phrase_starts and f"{token} {following}" not in phrase_set):
            plain.append(token)
        else:
            kept.append(token)
    text = f" {' '.join(kept)} "
    groups: list[tuple[str, list[str]]] = []
    for phrase, key in _PHRASES:
        pattern = f" {normalize_text(phrase)} "
        if pattern in text:
            if key not in [existing for existing, _ in groups]:
                groups.append((key, SEARCH_GROUPS[key]))
            text = text.replace(pattern, " ")
    terms = list(plain)
    for term in text.split():
        if term in STOP_WORDS:
            continue
        terms.append(term[:-1] if len(term) > 4 and term.endswith("s") else term)
    return groups, terms


def build_search_fields(*, name: str, property_type: str, room_types: list[str], gender_policy: str,
                        text_parts: list[str]) -> tuple[str, str]:
    """Return (search_text, type_keys) for a listing.

    ``type_keys`` holds canonical keys from structured fields (room types, property type,
    gender policy) so "dorm" finds a room type entered as "Dormitory" or "Domitory".
    ``search_text`` is a normalized blob of every renter-visible text field.
    """
    keys: set[str] = set()
    for label in [*room_types, property_type, gender_policy]:
        keys |= keys_for_label(label)
    type_keys = " ".join(sorted(keys))
    blob = " ".join(normalize_text(part) for part in [name, property_type, *room_types, gender_policy, *text_parts] if part)
    # Pad with spaces so whole-key matches can use LIKE '% key %'.
    return f" {blob} ", f" {type_keys} " if type_keys else ""


def listing_options() -> dict:
    return {
        "property_types": PROPERTY_TYPES,
        "management_types": MANAGEMENT_TYPES,
        "room_types": [
            {"label": label, "key": key, "unit": unit} for label, (key, unit) in ROOM_TYPES.items()
        ],
        "features": FEATURE_OPTIONS,
        "utilities_with_charges": sorted(UTILITIES_WITH_CHARGES),
        "conflicting_rules": [list(pair) for pair in CONFLICTING_RULES],
        "gender_policies": GENDER_POLICIES,
        "availability_statuses": AVAILABILITY_STATUSES,
        "barangays": BARANGAYS,
        "listing_statuses": list(LISTING_STATUSES),
    }
