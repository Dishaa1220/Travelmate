"""
routes/interests.py  -  Store what the user likes, and recommend places to visit next

GET /api/me/interests                       the user's interests + choices to pick from
PUT /api/me/interests                       {"interests": ["Beach", "Museum"]}  (max 12, [] clears)
GET /api/recommendations/next?trip_id=&limit=10
        "Places you may like next". Uses the user's interests and the places in
        their trips (the given trip counts double). Places already in any of
        their trips are never suggested.
        With trip_id, only places at that trip's destination are returned.

How a place is scored
  55%  how well its category matches (interests count 2, visited places 1, places
       from the chosen trip 2)
  30%  quality: its rating, blended with real user ratings from our reviews
  bonus for being in a city the user has just visited
Results are spread over cities (at most 3 per city) so the list is not one town.
"""
import re
import time
from collections import Counter
from datetime import datetime, timezone

from bson import ObjectId
from flask import Blueprint, g, jsonify, request

from auth_utils import token_required
from extensions import db
from routes.trips import own_trip

bp = Blueprint("interests", __name__, url_prefix="/api")

MAX_INTERESTS = 12
OPTION_LIMIT = 40
PER_CATEGORY = 100
TOP_CATEGORIES = 6
MAX_PER_CITY = 3
DEFAULT_LIMIT, MAX_LIMIT = 10, 30
CACHE_SECONDS = 600

PROJECTION = {
    "name": 1, "city": 1, "category": 1, "rating": 1, "entrance_fee_inr": 1,
    "user_rating_avg": 1, "user_rating_count": 1,
}

_categories = {"at": 0.0, "counts": []}


def error(message, status=400):
    return jsonify({"error": message}), status


def category_counts():
    """[(category, number of places)] most common first. Cached for 10 minutes."""
    if time.time() - _categories["at"] > CACHE_SECONDS or not _categories["counts"]:
        rows = db.places.aggregate([
            {"$match": {"category": {"$type": "string", "$ne": ""}}},
            {"$group": {"_id": "$category", "n": {"$sum": 1}}},
            {"$sort": {"n": -1}},
        ])
        _categories["counts"] = [(r["_id"], r["n"]) for r in rows]
        _categories["at"] = time.time()
    return _categories["counts"]


def user_interests(user_id):
    user = db.users.find_one({"_id": user_id}, {"interests": 1}) or {}
    items = user.get("interests")
    return [i for i in items if isinstance(i, str)] if isinstance(items, list) else []


# ------------------------------------------------------------ interests
@bp.get("/me/interests")
@token_required
def get_interests():
    me = ObjectId(g.user_id)
    return jsonify({
        "interests": user_interests(me),
        "options": [{"name": c, "count": n} for c, n in category_counts()[:OPTION_LIMIT]],
        "max": MAX_INTERESTS,
    }), 200


@bp.put("/me/interests")
@token_required
def save_interests():
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or not isinstance(data.get("interests"), list):
        return error("Send {\"interests\": [\"Beach\", ...]}.")

    known = {c.lower(): c for c, _ in category_counts()}
    chosen, unknown = [], []
    for item in data["interests"]:
        if not isinstance(item, str):
            return error("Every interest must be text.")
        canonical = known.get(item.strip().lower())
        if canonical is None:
            unknown.append(item[:30])
        elif canonical not in chosen:
            chosen.append(canonical)
    if unknown:
        return error(f"Unknown interest: {', '.join(unknown[:3])}.")
    if len(chosen) > MAX_INTERESTS:
        return error(f"Choose at most {MAX_INTERESTS} interests.")

    db.users.update_one(
        {"_id": ObjectId(g.user_id)},
        {"$set": {"interests": chosen, "interests_updated_at": datetime.now(timezone.utc)}},
    )
    return jsonify({"ok": True, "interests": chosen, "message": "Interests saved."}), 200


# ------------------------------------------------------------ recommendations
def quality(place):
    """0-1 from the dataset rating, blended with real user ratings if any."""
    rating = place.get("rating")
    rating = float(rating) if isinstance(rating, (int, float)) and not isinstance(rating, bool) else 3.0
    rating = min(max(rating, 0.0), 5.0)
    n = place.get("user_rating_count") or 0
    avg = place.get("user_rating_avg")
    if n and isinstance(avg, (int, float)):
        rating = (rating * 10 + avg * n) / (10 + n)   # 10 = weight of the dataset rating
    return rating / 5.0


def trip_area(trip, focus_cities):
    """Mongo filter for places belonging to this trip's destination.

    Uses the trip's destination (a city or a state). Trips made by hand have
    none, so the cities of the places already in the trip are used instead.
    """
    destination = str(trip.get("destination") or "").strip()
    names = [destination] if destination else sorted(str(c).strip() for c in focus_cities)
    if not names:
        return None
    patterns = [re.compile(f"^{re.escape(n)}$", re.IGNORECASE) for n in names]
    return {"$or": [{"city": {"$in": patterns}}, {"state": {"$in": patterns}}]}


def pick_reason(place, interests, visited_by_category, focus_by_category):
    cat = place.get("category")
    seen = focus_by_category.get(cat) or visited_by_category.get(cat)
    if seen:
        return f"Because you visited {seen}"
    if cat in interests:
        return f"Matches your interest in {cat}"
    return f"Popular in {cat}"


@bp.get("/recommendations/next")
@token_required
def recommend_next():
    try:
        limit = min(MAX_LIMIT, max(1, int(request.args.get("limit", DEFAULT_LIMIT))))
    except ValueError:
        return error("limit must be a number.")

    trip = None
    if request.args.get("trip_id"):
        trip = own_trip(request.args["trip_id"])
        if not trip:
            return error("Trip not found.", 404)

    me = ObjectId(g.user_id)
    interests = user_interests(me)

    my_trip_ids = [t["_id"] for t in db.trips.find({"user_id": me}, {"_id": 1})]
    trip_places = list(db.trip_places.find({"trip_id": {"$in": my_trip_ids}}, {"place_id": 1, "trip_id": 1}))
    visited_ids = {tp["place_id"] for tp in trip_places}
    focus_ids = {tp["place_id"] for tp in trip_places if trip and tp["trip_id"] == trip["_id"]}
    visited = {p["_id"]: p for p in db.places.find({"_id": {"$in": list(visited_ids)}}, PROJECTION)}

    weights = Counter()
    for cat in interests:
        weights[cat] += 2.0
    visited_by_category, focus_by_category = {}, {}
    visited_cities, focus_cities = set(), set()
    for pid, p in visited.items():
        cat, city = p.get("category"), p.get("city")
        if cat:
            weights[cat] += 2.0 if pid in focus_ids else 1.0
            visited_by_category.setdefault(cat, p.get("name"))
            if pid in focus_ids:
                focus_by_category.setdefault(cat, p.get("name"))
        if city:
            visited_cities.add(city)
            if pid in focus_ids:
                focus_cities.add(city)

    base = {
        "interests": interests,
        "visited": [p.get("name") for pid, p in visited.items() if pid in focus_ids][:5]
                   or [p.get("name") for p in list(visited.values())[:5]],
        "trip_name": trip.get("trip_name") if trip else None,
    }
    # Without a trip we need something to go on. With a trip, the destination is enough.
    if not weights and not trip:
        return jsonify({"needs_interests": True, "based_on": base, "places": [],
                        "message": "Choose your interests to get suggestions."}), 200

    best = max(weights.values(), default=1.0)
    candidates = {}
    if trip:
        # Only places at this trip's destination. Interests just change the order.
        area = trip_area(trip, focus_cities)
        if area:
            query = {**area, "_id": {"$nin": list(visited_ids)}}
            candidates = {p["_id"]: p for p in db.places.find(query, PROJECTION)}
    else:
        for cat, _ in weights.most_common(TOP_CATEGORIES):
            query = {"category": cat, "_id": {"$nin": list(visited_ids)}}
            for p in db.places.find(query, PROJECTION).sort("rating", -1).limit(PER_CATEGORY):
                candidates[p["_id"]] = p

    scored = []
    for p in candidates.values():
        cat_score = weights[p.get("category")] / best
        bonus = 0.15 if p.get("city") in focus_cities else (0.08 if p.get("city") in visited_cities else 0.0)
        scored.append((0.55 * cat_score + 0.30 * quality(p) + bonus, p))
    scored.sort(key=lambda x: (-x[0], str(x[1]["_id"])))

    results, per_city = [], Counter()
    for score, p in scored:
        city = p.get("city") or ""
        if not trip and per_city[city] >= MAX_PER_CITY:
            continue
        per_city[city] += 1
        results.append({
            "id": str(p["_id"]),
            "name": p.get("name", "Unknown place"),
            "city": p.get("city"),
            "category": p.get("category"),
            "rating": p.get("rating"),
            "entrance_fee_inr": p.get("entrance_fee_inr"),
            "reason": pick_reason(p, interests, visited_by_category, focus_by_category),
            "score": round(score, 3),
        })
        if len(results) >= limit:
            break

    return jsonify({"needs_interests": False, "based_on": base, "places": results}), 200