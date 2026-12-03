"""KNN ranking over real approved listings; no training data is fabricated.

Each listing becomes a feature vector built from its structured data: monthly price,
distance to campus (owner-reported), canonical room-type keys from every room type it
offers, barangay, and the optional attributes the renter asked about (amenities, gender
policy, property type). Attributes the renter did not ask about are left out so they do not
count as mismatches. Availability is not a similarity feature; the API ranks available
listings ahead of full ones separately. The renter's preferences form the query vector, and
listings are ordered by Euclidean distance after scaling, so the closest matches come first.
"""

from collections import Counter
from statistics import median

from sklearn.feature_extraction import DictVectorizer
from sklearn.neighbors import NearestNeighbors
from sklearn.preprocessing import StandardScaler

from .models import BoardingHouse
from .vocabulary import GROUP_IMPLIES, keys_for_label, normalize_text, primary_room_key


def _amenities(house: BoardingHouse) -> set[str]:
    values = {normalize_text(feature.value) for feature in house.features if feature.category in ("amenity", "bathroom")}
    values |= {normalize_text(item) for item in (house.amenities or "").split(",") if item.strip()}
    return {value for value in values if value}


def _room_keys(house: BoardingHouse) -> set[str]:
    labels = [room.room_type for room in house.rooms] or [house.room_type]
    keys = set()
    for label in labels:
        keys |= keys_for_label(label)
    return keys


def _features(*, price: float, distance: float, room_keys: set[str], location: str,
              gender: str, amenities: set[str]) -> dict[str, float]:
    values = {
        "monthly_price": price,
        "campus_distance_km": distance,
        f"location:{location}": 1.0,
    }
    if gender:
        values[f"gender:{gender}"] = 1.0
    values.update({f"room:{key}": 1.0 for key in room_keys})
    values.update({f"amenity:{amenity}": 1.0 for amenity in amenities})
    return values


def _location(house: BoardingHouse) -> str:
    return normalize_text(house.barangay) or normalize_text(house.location)


def rank_with_knn(
    houses: list[BoardingHouse],
    *,
    min_price: float | None,
    max_price: float | None,
    room_type: str | None,
    location: str | None,
    amenities: set[str],
    gender_policy: str | None = None,
) -> list[BoardingHouse] | None:
    """Return KNN order, or None when there is not enough data to compare."""
    if len(houses) < 2:
        return None
    wanted_gender = normalize_text(gender_policy) if gender_policy else ""

    distances = [float(house.campus_distance_km) for house in houses if house.campus_distance_km is not None]
    distance_median = median(distances) if distances else 0.0
    prices = [float(house.price) for house in houses]
    target_price = (
        (min_price + max_price) / 2
        if min_price is not None and max_price is not None
        else max_price * 0.9
        if max_price is not None
        else min_price
        if min_price is not None
        else median(prices)
    )
    common_location = Counter(_location(house) for house in houses).most_common(1)[0][0]
    query_location = common_location
    if location:
        wanted = normalize_text(location)
        query_location = next((_location(h) for h in houses if wanted and wanted in _location(h)), common_location)
    if room_type:
        # Use what the renter selected (its primary key and what that implies), not every
        # synonym in the label, so "Dormitory Bed" prefers dormitories over bed spacers.
        key = primary_room_key(room_type)
        query_room_keys = {key, *GROUP_IMPLIES.get(key, set())} if key else keys_for_label(room_type)
    else:
        counts = Counter(key for house in houses for key in _room_keys(house))
        query_room_keys = {counts.most_common(1)[0][0]} if counts else set()

    rows = [
        _features(
            price=float(house.price),
            distance=float(house.campus_distance_km) if house.campus_distance_km is not None else distance_median,
            room_keys=_room_keys(house),
            location=_location(house),
            # Only compare optional attributes the renter asked about.
            gender=normalize_text(house.gender_policy) if wanted_gender and normalize_text(house.gender_policy) == wanted_gender else "",
            amenities=_amenities(house) & amenities,
        )
        for house in houses
    ]
    query = _features(
        price=target_price,
        distance=distance_median,
        room_keys=query_room_keys,
        location=query_location,
        gender=wanted_gender,
        amenities=amenities,
    )

    vectorizer = DictVectorizer(sparse=True)
    rows.append(query)  # fit the vocabulary on the query too so requested-but-unlisted attributes count
    matrix = vectorizer.fit_transform(rows)[:-1]
    query_matrix = vectorizer.transform([query])
    # Sparse scaling handles both numeric values and binary categorical features.
    scaler = StandardScaler(with_mean=False)
    matrix = scaler.fit_transform(matrix)
    query_matrix = scaler.transform(query_matrix)
    neighbors = NearestNeighbors(n_neighbors=len(houses), metric="euclidean", algorithm="brute")
    neighbors.fit(matrix)
    indices = neighbors.kneighbors(query_matrix, return_distance=False)[0]
    return [houses[index] for index in indices]
