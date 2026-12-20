"""
google_places.py  -  Hotels / restaurants via Google Places API (New)

Needs GOOGLE_PLACES_API_KEY in backend/.env (never in this file, never committed,
never sent to the Flutter app). Works with a Maps Demo Key or a normal key.
Optional: GOOGLE_PLACES_PHOTOS=1 in .env to also request photos (the demo key may not allow them).
"""
import os
import hashlib
import json
from datetime import datetime, timezone

import requests

from extensions import db

API_KEY = os.environ.get("GOOGLE_PLACES_API_KEY", "")
BASE = "https://places.googleapis.com/v1"

# Only request fields you show: you are billed by the fields in the mask.
_FIELDS = [
    "places.id",
    "places.displayName",
    "places.formattedAddress",
    "places.location",
    "places.rating",
    "places.userRatingCount",
    "places.priceLevel",
]
if os.environ.get("GOOGLE_PLACES_PHOTOS") == "1":
    _FIELDS.append("places.photos.name")
FIELD_MASK = ",".join(_FIELDS)

PRICE_RANK = {
    "PRICE_LEVEL_FREE": 0,
    "PRICE_LEVEL_INEXPENSIVE": 1,
    "PRICE_LEVEL_MODERATE": 2,
    "PRICE_LEVEL_EXPENSIVE": 3,
    "PRICE_LEVEL_VERY_EXPENSIVE": 4,
}
# budget tier -> highest price level allowed
TIER_MAX_PRICE = {"budget": 1, "standard": 2, "luxury": 4}

CACHE_HOURS = 24  # keep short: Google limits how long place data may be stored


def ensure_cache_index():
    """Call once at startup (safe to call repeatedly)."""
    db.places_cache.create_index("created_at", expireAfterSeconds=CACHE_HOURS * 3600)


class GoogleError(Exception):
    pass


def _cache_key(kind, payload):
    raw = json.dumps([kind, payload], sort_keys=True)
    return hashlib.sha256(raw.encode()).hexdigest()


def _post(path, body, kind):
    if not API_KEY:
        raise GoogleError("GOOGLE_PLACES_API_KEY is not set")

    key = _cache_key(kind, body)
    hit = db.places_cache.find_one({"_id": key})
    if hit:
        return hit["places"]

    try:
        r = requests.post(
            f"{BASE}/{path}",
            json=body,
            headers={
                "X-Goog-Api-Key": API_KEY,
                "X-Goog-FieldMask": FIELD_MASK,
                "Content-Type": "application/json",
            },
            timeout=10,
        )
    except requests.RequestException as e:
        raise GoogleError("Google Places unreachable") from e
    if r.status_code != 200:
        try:
            detail = (r.json().get("error") or {}).get("message", "")
        except ValueError:
            detail = ""
        raise GoogleError(f"Google Places error {r.status_code}: {detail[:160]}".strip())

    places = [_clean(p) for p in r.json().get("places", [])]
    db.places_cache.replace_one(
        {"_id": key},
        {"_id": key, "places": places, "created_at": datetime.now(timezone.utc)},
        upsert=True,
    )
    return places


def _clean(p):
    photos = p.get("photos") or []
    return {
        "place_id": p.get("id"),
        "name": (p.get("displayName") or {}).get("text"),
        "address": p.get("formattedAddress"),
        "lat": (p.get("location") or {}).get("latitude"),
        "lon": (p.get("location") or {}).get("longitude"),
        "rating": p.get("rating"),
        "rating_count": p.get("userRatingCount", 0),
        "price_level": PRICE_RANK.get(p.get("priceLevel")),  # 0-4 or None
        "photo": photos[0]["name"] if photos else None,
    }


def rank(places, m=50, default_mean=4.0):
    """Weighted rating: a 4.8 from 5 reviews should not beat a 4.5 from 2000."""
    rated = [p["rating"] for p in places if p.get("rating")]
    c = sum(rated) / len(rated) if rated else default_mean

    def score(p):
        r, v = p.get("rating") or 0, p.get("rating_count") or 0
        return (v / (v + m)) * r + (m / (v + m)) * c

    for p in places:
        p["score"] = round(score(p), 3)
    return sorted(places, key=lambda p: p["score"], reverse=True)


def nearby(lat, lon, place_type, radius_m=5000, limit=15, tier=None):
    """place_type: 'lodging' for hotels, 'restaurant' for food."""
    body = {
        "includedTypes": [place_type],
        "maxResultCount": min(limit, 20),
        "locationRestriction": {
            "circle": {"center": {"latitude": lat, "longitude": lon}, "radius": float(radius_m)}
        },
    }
    places = _post("places:searchNearby", body, f"nearby-{place_type}")
    return _filter_and_rank(places, tier)


def text_search(query, lat=None, lon=None, limit=15, tier=None):
    """e.g. 'vegetarian restaurants in Manali'."""
    body = {"textQuery": query, "maxResultCount": min(limit, 20)}
    if lat is not None and lon is not None:
        body["locationBias"] = {
            "circle": {"center": {"latitude": lat, "longitude": lon}, "radius": 10000.0}
        }
    places = _post("places:searchText", body, "text")
    return _filter_and_rank(places, tier)


def _filter_and_rank(places, tier):
    if tier in TIER_MAX_PRICE:
        cap = TIER_MAX_PRICE[tier]
        # keep places with unknown price: Google often omits it
        places = [p for p in places if p["price_level"] is None or p["price_level"] <= cap]
    return rank(places)


def fetch_photo(photo_name, width=400):
    """Proxy a photo so the API key never reaches the app. Returns (bytes, content_type)."""
    if not API_KEY:
        raise GoogleError("GOOGLE_PLACES_API_KEY is not set")
    try:
        r = requests.get(
            f"{BASE}/{photo_name}/media",
            params={"maxWidthPx": width, "key": API_KEY},
            timeout=10,
        )
    except requests.RequestException as e:
        raise GoogleError("Google photo unreachable") from e
    if r.status_code != 200:
        raise GoogleError(f"Google photo error {r.status_code}")
    return r.content, r.headers.get("Content-Type", "image/jpeg")