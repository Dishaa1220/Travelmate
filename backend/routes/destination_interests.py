import re
import time

from flask import Blueprint, jsonify, request

from auth_utils import token_required
from extensions import db

bp = Blueprint("destination_interests", __name__, url_prefix="/api")

# ---------------------------------------------------------------------------
# Which interests does a destination really offer?
#
# Rule 1 (place-based): count the places of the destination whose category,
# name or significance contains one of the words. The interest is offered
# when the count reaches the minimum.
# Rule 2 (review-based): for interests that are not a type of place (food,
# relaxation, adventure), count the places whose reviews mention the words.
#
# To change what counts, edit the words and the minimum numbers below.
# ---------------------------------------------------------------------------

PLACE_WORDS = {
    "beach": (["beach", "beaches", "seashore", "coast"], 1),
    "spiritual": (["temple", "mandir", "religious", "church", "cathedral",
                   "mosque", "masjid", "gurudwara", "gurdwara", "dargah",
                   "ashram", "monastery", "ghat", "shrine", "pilgrimage"], 2),
    "historical": (["fort", "palace", "tomb", "memorial", "monument",
                    "historical", "heritage", "ruins", "mahal", "gate"], 2),
    "nature": (["hill", "hills", "waterfall", "waterfalls", "falls", "lake",
                "valley", "forest", "backwater", "backwaters", "dam", "park",
                "garden", "gardens", "cave", "caves", "nature", "river",
                "viewpoint"], 2),
    "wildlife": (["wildlife", "sanctuary", "zoo", "safari", "tiger", "bird"], 1),
    "culture": (["museum", "gallery", "cultural", "art", "theatre", "theater",
                 "library"], 1),
    "shopping": (["market", "bazaar", "mall", "shopping", "emporium"], 1),
    "adventure": (["trek", "trekking", "rafting", "camping", "adventure",
                   "paragliding", "zipline", "ropeway"], 1),
}

# (regular expression for the reviews, minimum number of places)
REVIEW_WORDS = {
    "food": (r"\b(food|cuisine|restaurants?|street food|thali|snacks)\b", 3),
    "relaxation": (r"\b(peaceful|calm|serene|quiet|relaxing|tranquil)\b", 3),
    "adventure": (r"\b(trekking|trek|rafting|camping|paragliding|zipline|"
                  r"zip line|water sports|adventure)\b", 3),
}

LABELS = {
    "beach": "Beach", "spiritual": "Spiritual", "historical": "Historical",
    "nature": "Nature", "wildlife": "Wildlife", "adventure": "Adventure",
    "food": "Food", "shopping": "Shopping", "culture": "Culture",
    "relaxation": "Relaxation",
}

_PATTERNS = {
    key: re.compile(r"\b(" + "|".join(re.escape(w) for w in words) + r")\b",
                    re.IGNORECASE)
    for key, (words, _minimum) in PLACE_WORDS.items()
}

CACHE_SECONDS = 3600
_cache = {}


def _region_filter(name):
    exact = {"$regex": f"^{re.escape(name)}$", "$options": "i"}
    return {"$or": [{"city": exact}, {"state": exact}]}


def _compute(destination):
    flt = _region_filter(destination)
    places = list(db.places.find(
        flt, {"name": 1, "category": 1, "significance": 1, "city": 1, "state": 1}))
    if not places:
        return None

    place_hits = {key: 0 for key in PLACE_WORDS}
    for p in places:
        text = " ".join(str(p.get(f) or "") for f in ("category", "name", "significance"))
        for key, pattern in _PATTERNS.items():
            if pattern.search(text):
                place_hits[key] += 1

    review_hits = {}
    for key, (regex, _minimum) in REVIEW_WORDS.items():
        review_hits[key] = db.places.count_documents(
            {**flt, "review_text": {"$regex": regex, "$options": "i"}})

    interests = []
    for key in LABELS:
        count = 0
        offered = False
        if key in PLACE_WORDS:
            minimum = PLACE_WORDS[key][1]
            count = place_hits[key]
            offered = count >= minimum
        if key in REVIEW_WORDS:
            minimum = REVIEW_WORDS[key][1]
            if review_hits[key] >= minimum:
                offered = True
                count = max(count, review_hits[key])
        if offered:
            interests.append({"key": key, "label": LABELS[key], "places": count})

    interests.sort(key=lambda i: -i["places"])
    first = places[0]
    name = first.get("city") if str(first.get("city", "")).lower() == destination.lower() \
        else first.get("state")
    return {
        "found": True,
        "destination": name or destination,
        "total_places": len(places),
        "interests": interests,
    }


@bp.get("/destination-interests")
@token_required
def destination_interests():
    destination = (request.args.get("destination") or "").strip()
    if len(destination) < 2:
        return jsonify({"error": "Enter a destination."}), 400

    key = destination.lower()
    cached = _cache.get(key)
    if cached and time.time() - cached[0] < CACHE_SECONDS:
        return jsonify(cached[1])

    result = _compute(destination)
    if result is None:
        result = {
            "found": False,
            "destination": destination,
            "total_places": 0,
            "interests": [],
            "message": f'We have no data for "{destination}".',
        }
    _cache[key] = (time.time(), result)
    return jsonify(result)