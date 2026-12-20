"""
routes/dynamic_itinerary.py  -  Smart re-plan of an existing trip

POST /api/trips/<trip_id>/optimize
Body (all optional):
    {"apply": false, "budget": 15000, "people": 2}

apply=false -> only shows what would change (preview)
apply=true  -> saves the new day/order to the database

What it checks
  1. WEATHER  : outdoor places on a rainy day are moved to a dry day
  2. TIME     : a day with more than 9 hours of sightseeing is split up
  3. DISTANCE : places inside each day are re-ordered to shorten travel
  4. BUDGET   : warns if entry fees are a big part of the budget (advice only)
"""
import math
from datetime import timedelta

import requests
from flask import Blueprint, current_app, jsonify, request
from pymongo.errors import DuplicateKeyError

from auth_utils import token_required
from extensions import db
from routes.trips import own_trip, place_coords, json_error
from routes.trip_tools import get_forecast, OWM_KEY

bp = Blueprint("dynamic_itinerary", __name__, url_prefix="/api/trips")

DAY_CAPACITY_HRS = 9.0   # most hours of sightseeing in one day
DEFAULT_HOURS = 2.0      # used when a place has no time_needed_hrs
RAIN_LIMIT = 0.4         # rain chance at or above this = rainy day
MIN_GAIN = 0.10          # only re-order a day if it saves at least 10% distance
MAX_TRIP_DAYS = 60

OUTDOOR_WORDS = (
    "beach", "park", "garden", "trek", "hill", "waterfall", "falls", "lake",
    "fort", "viewpoint", "view point", "wildlife", "safari", "sanctuary",
    "adventure", "nature", "trail", "camp", "river", "island", "dam", "peak",
    "valley", "forest", "zoo", "sunset", "market", "ghat",
)


# ------------------------------------------------------------ small helpers
def is_outdoor(category, name):
    text = f"{category or ''} {name or ''}".lower()
    return any(word in text for word in OUTDOOR_WORDS)


def haversine_km(a, b):
    lat1, lon1, lat2, lon2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = (math.sin((lat2 - lat1) / 2) ** 2
         + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2)
    return 6371 * 2 * math.asin(math.sqrt(h))


def route_km(places):
    pts = [(p["lat"], p["lon"]) for p in places if p["lat"] is not None]
    return sum(haversine_km(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def nearest_neighbour(places):
    """Keep the first place as the start, then always go to the closest next one.
    Places without coordinates stay at the end in their old order."""
    with_xy = [p for p in places if p["lat"] is not None]
    without = [p for p in places if p["lat"] is None]
    if len(with_xy) < 3:
        return list(places)
    ordered = [with_xy.pop(0)]
    while with_xy:
        last = (ordered[-1]["lat"], ordered[-1]["lon"])
        nxt = min(with_xy, key=lambda p: haversine_km(last, (p["lat"], p["lon"])))
        with_xy.remove(nxt)
        ordered.append(nxt)
    return ordered + without


def day_hours(places):
    return sum(p["hours"] for p in places)


def pct(value):
    return f"{round(value * 100)}%"


# ------------------------------------------------------------ core logic
def move_place(days, place, from_day, to_day):
    days[from_day].remove(place)
    days.setdefault(to_day, []).append(place)


def pick_dry_day(days, from_day, place, rain, total_days):
    """Best other day for an outdoor place: known dry first, then unknown weather."""
    best, best_key = None, None
    for d in range(1, total_days + 1):
        if d == from_day:
            continue
        r = rain.get(d)
        if r is not None and r >= RAIN_LIMIT:
            continue  # also rainy
        if day_hours(days.get(d, [])) + place["hours"] > DAY_CAPACITY_HRS:
            continue
        key = (0 if r is not None else 1, r if r is not None else 0.5,
               day_hours(days.get(d, [])))
        if best_key is None or key < best_key:
            best, best_key = d, key
    return best


def optimize(days, total_days, rain, budget=None, people=1):
    """days: {day_number: [place dict, ...]} in visiting order (changed in place).
    rain: {day_number: rain chance 0-1} only for days that have forecast data.
    Returns (changes, summary)."""
    changes = []
    rainy_days = sorted(d for d, r in rain.items() if r >= RAIN_LIMIT)
    distance_before = sum(route_km(v) for v in days.values())

    # 1) WEATHER ------------------------------------------------------------
    for d in rainy_days:
        stuck = []
        for p in [p for p in days.get(d, []) if p["outdoor"]]:
            target = pick_dry_day(days, d, p, rain, total_days)
            if target is None:
                stuck.append(p["name"])
                continue
            move_place(days, p, d, target)
            tr = rain.get(target)
            where = f"Day {target}" + (f" (rain {pct(tr)})" if tr is not None else "")
            changes.append({
                "type": "weather",
                "message": f"Moved {p['name']} from Day {d} (rain {pct(rain[d])}) to {where}.",
            })
        if stuck:
            changes.append({
                "type": "info",
                "message": (f"Day {d} has {pct(rain[d])} chance of rain and no dry day "
                            f"has room for: {', '.join(stuck)}. Carry an umbrella."),
            })

    # 2) TIME ---------------------------------------------------------------
    for d in sorted(days):
        while day_hours(days[d]) > DAY_CAPACITY_HRS and len(days[d]) > 1:
            p = days[d][-1]
            options = [
                t for t in range(1, total_days + 1)
                if t != d
                and day_hours(days.get(t, [])) + p["hours"] <= DAY_CAPACITY_HRS
                and not (p["outdoor"] and rain.get(t, 0) >= RAIN_LIMIT)
            ]
            if not options:
                changes.append({
                    "type": "info",
                    "message": (f"Day {d} is very full ({day_hours(days[d]):.1f} hours) and "
                                "no other day has room. Consider adding a day."),
                })
                break
            target = min(options, key=lambda t: day_hours(days.get(t, [])))
            move_place(days, p, d, target)
            changes.append({
                "type": "time",
                "message": f"Day {d} was too long, so {p['name']} moved to Day {target}.",
            })

    # 3) DISTANCE -----------------------------------------------------------
    for d in sorted(days):
        before = route_km(days[d])
        new_order = nearest_neighbour(days[d])
        after = route_km(new_order)
        if before > 0 and after < before * (1 - MIN_GAIN):
            days[d] = new_order
            changes.append({
                "type": "distance",
                "message": f"Re-ordered Day {d}: travel {before:.1f} km -> {after:.1f} km.",
            })

    # 4) BUDGET (advice only) -----------------------------------------------
    if budget:
        all_places = [p for v in days.values() for p in v]
        fees_total = sum(p["fee"] for p in all_places) * people
        if fees_total > 0.15 * budget:
            costly = sorted(all_places, key=lambda p: p["fee"], reverse=True)[:2]
            names = ", ".join(f"{p['name']} (Rs {round(p['fee'])})" for p in costly if p["fee"] > 0)
            changes.append({
                "type": "budget",
                "message": (f"Entry fees come to Rs {round(fees_total):,} for {people} "
                            f"person(s), which is {round(fees_total / budget * 100)}% of your "
                            f"budget. Costliest: {names}. Consider skipping one."),
            })

    distance_after = sum(route_km(v) for v in days.values())
    summary = {
        "distance_before_km": round(distance_before, 1),
        "distance_after_km": round(distance_after, 1),
        "rainy_days": rainy_days,
    }
    return changes, summary


# ------------------------------------------------------------ database side
PLACE_FIELDS = {
    "name": 1, "city": 1, "category": 1, "time_needed_hrs": 1, "entrance_fee_inr": 1,
    "latitude": 1, "longitude": 1, "lat": 1, "lon": 1, "lng": 1,
}


def load_days(trip):
    items = list(db.trip_places.find({"trip_id": trip["_id"]}).sort(
        [("day_number", 1), ("visit_order", 1)]))
    ids = [i["place_id"] for i in items]
    docs = {p["_id"]: p for p in db.places.find({"_id": {"$in": ids}}, PLACE_FIELDS)}

    days = {}
    for item in items:
        doc = docs.get(item["place_id"])
        if not doc:
            continue
        lat, lon = place_coords(doc)
        try:
            hours = float(doc.get("time_needed_hrs"))
            if hours <= 0:
                hours = DEFAULT_HOURS
        except (TypeError, ValueError):
            hours = DEFAULT_HOURS
        fee = doc.get("entrance_fee_inr")
        fee = float(fee) if isinstance(fee, (int, float)) and not isinstance(fee, bool) else 0.0
        days.setdefault(item.get("day_number", 1), []).append({
            "tp_id": item["_id"],
            "name": doc.get("name", "Unknown place"),
            "hours": hours,
            "fee": fee,
            "lat": lat,
            "lon": lon,
            "outdoor": is_outdoor(doc.get("category"), doc.get("name")),
        })
    return days


def trip_length(trip):
    start, end = trip.get("start_date"), trip.get("end_date")
    if start and end:
        return max(1, min((end - start).days + 1, MAX_TRIP_DAYS))
    return 0


def rain_by_day(trip, days):
    """{day_number: rain chance} for trip days that fall inside the forecast.
    Returns ({}, note) when the weather cannot be checked."""
    start = trip.get("start_date")
    if not start:
        return {}, "Set trip start and end dates to enable weather checks."
    if not OWM_KEY:
        return {}, "Weather key is not set on the server."

    anchor = next((p for v in days.values() for p in v if p["lat"] is not None), None)
    if not anchor:
        return {}, "No place in this trip has coordinates, so weather was skipped."

    try:
        forecast = get_forecast(anchor["lat"], anchor["lon"])
    except requests.RequestException:
        current_app.logger.warning("Dynamic itinerary: weather lookup failed")
        return {}, "Weather could not be loaded, so it was skipped."

    by_date = {f["date"]: f["rain_chance"] for f in forecast}
    first = start.date()
    rain = {}
    for d in range(1, MAX_TRIP_DAYS + 1):
        key = (first + timedelta(days=d - 1)).isoformat()
        if key in by_date:
            rain[d] = by_date[key]
    if not rain:
        return {}, "Trip dates are outside the 5-day forecast, so weather was skipped."
    return rain, None


def save_days(trip_id, days):
    """Two phases so a unique index on trip + day + order is never violated."""
    flat = []
    for day, places in days.items():
        for order, p in enumerate(places, start=1):
            flat.append((p["tp_id"], day, order))

    for n, (tp_id, day, _) in enumerate(flat, start=1):
        db.trip_places.update_one(
            {"_id": tp_id, "trip_id": trip_id},
            {"$set": {"day_number": day, "visit_order": -n}},
        )
    for tp_id, day, order in flat:
        db.trip_places.update_one(
            {"_id": tp_id, "trip_id": trip_id},
            {"$set": {"visit_order": order}},
        )


@bp.post("/<trip_id>/optimize")
@token_required
def optimize_trip(trip_id):
    trip = own_trip(trip_id)
    if not trip:
        return json_error("Trip not found.", 404)

    data = request.get_json(silent=True) or {}
    apply_changes = data.get("apply") is True

    budget = data.get("budget")
    if budget not in (None, ""):
        try:
            budget = float(budget)
        except (TypeError, ValueError):
            return json_error("Budget must be a number.")
        if budget <= 0:
            return json_error("Budget must be greater than 0.")
    else:
        budget = None
    try:
        people = max(1, int(data.get("people", 1)))
    except (TypeError, ValueError):
        return json_error("People must be a whole number.")

    days = load_days(trip)
    if not days:
        return jsonify({
            "applied": False, "changes": [], "days": [], "summary": {},
            "message": "Add some places to the trip first.",
        }), 200

    total_days = max(max(days), trip_length(trip))
    rain, weather_note = rain_by_day(trip, days)
    changes, summary = optimize(days, total_days, rain, budget, people)
    if weather_note:
        changes.insert(0, {"type": "info", "message": weather_note})

    real_changes = [c for c in changes if c["type"] in ("weather", "time", "distance")]
    applied = False
    if apply_changes and real_changes:
        try:
            save_days(trip["_id"], days)
        except DuplicateKeyError:
            return json_error("Could not save the new order. Please try again.", 409)
        applied = True

    return jsonify({
        "applied": applied,
        "can_apply": bool(real_changes),
        "changes": changes,
        "summary": summary,
        "days": [
            {
                "day": d,
                "hours": round(day_hours(days.get(d, [])), 1),
                "rain_chance": rain.get(d),
                "places": [{"name": p["name"], "hours": p["hours"]} for p in days.get(d, [])],
            }
            for d in range(1, total_days + 1)
        ],
        "message": ("Your plan already looks good." if not real_changes
                    else ("Changes saved." if applied else "Here is what would change.")),
    }), 200