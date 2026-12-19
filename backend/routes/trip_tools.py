"""
routes/trip_tools.py  -  Weather, Packing Assistant, Budget Planner

Registered in app.py as:
    from routes import auth, recommend, trips, itinerary, trip_tools
    app.register_blueprint(trip_tools.bp)

Needs OPENWEATHER_API_KEY in backend/.env (never commit it).

Endpoints (all need the login token):
    GET  /api/weather?lat=&lon=
    GET  /api/trips/<trip_id>/packing?days=&lat=&lon=&activity=beach
    POST /api/budget/estimate
    POST /api/trips/<trip_id>/expenses
    GET  /api/trips/<trip_id>/budget-status
"""
import os
import time

import requests
from flask import Blueprint, current_app, jsonify, request

from extensions import db
from auth_utils import token_required

bp = Blueprint("trip_tools", __name__, url_prefix="/api")

OWM_KEY = os.environ.get("OPENWEATHER_API_KEY", "")
CACHE_SECONDS = 3 * 60 * 60  # cache forecasts 3h to stay inside the free tier


# ---------------------------------------------------------------- WEATHER
def get_forecast(lat, lon):
    """5-day / 3-hour forecast summarised per day. Cached in MongoDB."""
    key = f"{round(lat, 2)}:{round(lon, 2)}"
    cached = db.weather_cache.find_one({"_id": key})
    if cached and time.time() - cached["ts"] < CACHE_SECONDS:
        return cached["days"]

    r = requests.get(
        "https://api.openweathermap.org/data/2.5/forecast",
        params={"lat": lat, "lon": lon, "units": "metric", "appid": OWM_KEY},
        timeout=10,
    )
    r.raise_for_status()

    days = {}
    for item in r.json()["list"]:
        date = item["dt_txt"][:10]
        d = days.setdefault(date, {"temps": [], "rain": 0.0, "conditions": []})
        d["temps"].append(item["main"]["temp"])
        d["rain"] = max(d["rain"], item.get("pop", 0))  # probability of rain
        d["conditions"].append(item["weather"][0]["main"])

    out = [
        {
            "date": date,
            "min": round(min(v["temps"]), 1),
            "max": round(max(v["temps"]), 1),
            "rain_chance": round(v["rain"], 2),
            "summary": max(set(v["conditions"]), key=v["conditions"].count),
        }
        for date, v in sorted(days.items())
    ]
    db.weather_cache.replace_one(
        {"_id": key}, {"_id": key, "ts": time.time(), "days": out}, upsert=True
    )
    return out


@bp.route("/weather", methods=["GET"])
@token_required
def weather():
    try:
        lat = float(request.args["lat"])
        lon = float(request.args["lon"])
    except (KeyError, ValueError):
        return jsonify({"error": "lat and lon are required numbers"}), 400
    if not OWM_KEY:
        return jsonify({"error": "OPENWEATHER_API_KEY is not set on the server"}), 503
    try:
        return jsonify({"forecast": get_forecast(lat, lon)})
    except requests.HTTPError as e:
        code = e.response.status_code if e.response is not None else None
        current_app.logger.warning("OpenWeather HTTP error %s", code)
        if code == 401:
            return jsonify({"error": "OpenWeather rejected the API key. "
                                     "New keys can take a while to activate."}), 502
        return jsonify({"error": f"OpenWeather returned error {code}"}), 502
    except requests.RequestException:
        current_app.logger.exception("OpenWeather request failed")
        return jsonify({"error": "Could not reach OpenWeather. "
                                 "Check the internet connection or DNS."}), 502


# ---------------------------------------------------------------- PACKING
BASE_ITEMS = [
    "ID / tickets",
    "Phone + charger",
    "Power bank",
    "Medicines",
    "Toiletries",
    "Reusable water bottle",
]

ACTIVITY_ITEMS = {
    "beach": ["Swimwear", "Sunscreen", "Flip-flops", "Sunglasses", "Beach towel"],
    "trekking": ["Trekking shoes", "Backpack", "First-aid kit", "Torch", "Energy snacks"],
    "temple": ["Modest clothing", "Easy-to-remove footwear"],
    "city": ["Comfortable walking shoes", "Day bag"],
    "adventure": ["Sports shoes", "Quick-dry clothes", "Action camera"],
}


def build_packing_list(days, forecast=None, activities=None):
    items = list(BASE_ITEMS)
    items.append(f"Clothes for {days} days (re-wear or laundry if > 7)")

    if forecast:
        coldest = min(d["min"] for d in forecast)
        hottest = max(d["max"] for d in forecast)
        rainy = any(d["rain_chance"] >= 0.4 for d in forecast)
        if coldest < 10:
            items += ["Jacket", "Thermals", "Gloves", "Woollen cap"]
        elif coldest < 18:
            items += ["Light jacket / sweater"]
        if hottest > 30:
            items += ["Cotton clothes", "Sunscreen", "Cap / hat", "Sunglasses"]
        if rainy:
            items += ["Umbrella / raincoat", "Waterproof bag cover"]

    for act in activities or []:
        items += ACTIVITY_ITEMS.get(act.lower(), [])

    return sorted(set(items))  # de-duplicated


@bp.route("/trips/<trip_id>/packing", methods=["GET"])
@token_required
def packing(trip_id):
    # The app sends days / lat / lon, so no trip lookup is needed here.
    days = request.args.get("days", type=int) or 3
    days = max(1, min(days, 60))
    lat = request.args.get("lat", type=float)
    lon = request.args.get("lon", type=float)
    activities = request.args.getlist("activity")

    forecast = None
    if lat is not None and lon is not None and OWM_KEY:
        try:
            forecast = get_forecast(lat, lon)
        except requests.RequestException:
            pass  # still return a list without weather rules

    return jsonify({
        "items": build_packing_list(days, forecast, activities),
        "used_weather": bool(forecast),
    })


# ---------------------------------------------------------------- BUDGET
# Rough per-person per-day estimates in INR. Tune these for your data.
TIER_COSTS = {
    "budget":   {"stay": 800,  "food": 400,  "transport": 300,  "activities": 200},
    "standard": {"stay": 2500, "food": 800,  "transport": 600,  "activities": 500},
    "luxury":   {"stay": 7000, "food": 2000, "transport": 1500, "activities": 1500},
}


TIER_ORDER = ["luxury", "standard", "budget"]  # best first
TIER_PER_DAY = {t: sum(c.values()) for t, c in TIER_COSTS.items()}
BUFFER = 0.10  # keep 10% of the budget unspent for surprises

# When the budget is very small, split it in the same proportions as the budget tier.
_BASE = TIER_PER_DAY["budget"]
SHARES = {k: v / _BASE for k, v in TIER_COSTS["budget"].items()}


def plan_for_budget(days, people, budget):
    """Fit the trip to the user's budget instead of just saying over/under."""
    person_days = days * people
    usable = budget * (1 - BUFFER)
    usable_pppd = usable / person_days  # usable money per person per day

    # 1) Best tier that fits inside the budget (after the buffer).
    #    If there is money left before the next tier, spread it over the
    #    categories so the user gets a better plan instead of unused cash.
    for i, tier in enumerate(TIER_ORDER):
        if TIER_PER_DAY[tier] <= usable_pppd:
            factor = usable_pppd / TIER_PER_DAY[tier]
            if i > 0:  # stay just below the next better tier
                factor = min(factor, TIER_PER_DAY[TIER_ORDER[i - 1]] / TIER_PER_DAY[tier])
            else:      # luxury: no higher tier, do not inflate prices
                factor = 1.0
            alloc = {k: round(v * factor * person_days) for k, v in TIER_COSTS[tier].items()}
            planned = sum(alloc.values())
            tips = [f"Your budget covers a {tier}-level trip for {days} days and {people} people."]
            if factor >= 1.15:
                tips.append("You have room for better stays, food and activities in each category.")
            tips.append("About 10% is kept as a buffer for emergencies and small extras.")
            return {
                "status": "comfortable",
                "tier": tier,
                "allocation": alloc,
                "planned_total": planned,
                "buffer": round(budget - planned),
                "per_person_per_day": round(planned / person_days),
                "suggestions": tips,
            }

    # 2) Budget is smaller than the cheapest tier: squeeze it, and show options
    alloc = {k: round(usable * share) for k, share in SHARES.items()}
    planned = sum(alloc.values())
    min_cost = _BASE * person_days
    max_days = int(budget // (_BASE * people))
    max_people = int(budget // (_BASE * days))
    status = "tight" if usable_pppd >= 0.6 * _BASE else "very_tight"

    tips = [
        f"The cheapest normal plan for {days} days and {people} people costs about "
        f"Rs {round(min_cost):,}. Your budget is Rs {round(budget):,}.",
    ]
    if max_days >= 1:
        tips.append(f"Option: keep {people} people but travel {max_days} day(s).")
    if max_people >= 1:
        tips.append(f"Option: keep {days} days but travel with {max_people} person(s).")
    tips.append("To save: stay in hostels or dorms, use buses and shared transport, "
                "eat local food, and choose free attractions.")
    return {
        "status": status,
        "tier": None,
        "allocation": alloc,
        "planned_total": planned,
        "buffer": round(budget - planned),
        "per_person_per_day": round(planned / person_days),
        "min_budget_needed": round(min_cost),
        "max_days_affordable": max_days,
        "max_people_affordable": max_people,
        "suggestions": tips,
    }


@bp.route("/budget/estimate", methods=["POST"])
@token_required
def budget_estimate():
    data = request.get_json(silent=True) or {}
    try:
        days = int(data.get("days", 0))
        people = int(data.get("people", 1))
    except (TypeError, ValueError):
        return jsonify({"error": "days and people must be numbers"}), 400
    tier = data.get("tier", "standard")
    if days < 1 or people < 1 or tier not in TIER_COSTS:
        return jsonify({"error": "days>=1, people>=1 and tier in budget/standard/luxury required"}), 400

    per_day = TIER_COSTS[tier]
    breakdown = {k: v * days * people for k, v in per_day.items()}
    total = sum(breakdown.values())
    result = {
        "tier": tier,
        "breakdown": breakdown,
        "total": total,
        "per_person": round(total / people),
    }

    if data.get("budget") not in (None, ""):  # user's own budget -> fit a plan to it
        try:
            budget = float(data["budget"])
        except (TypeError, ValueError):
            return jsonify({"error": "budget must be a number"}), 400
        if budget <= 0:
            return jsonify({"error": "budget must be greater than 0"}), 400
        result["user_budget"] = budget
        result["within_budget"] = total <= budget
        result["plan"] = plan_for_budget(days, people, budget)
    return jsonify(result)


@bp.route("/trips/<trip_id>/expenses", methods=["POST"])
@token_required
def add_expense(trip_id):
    data = request.get_json(silent=True) or {}
    try:
        doc = {
            "trip_id": trip_id,
            "category": data["category"],
            "amount": float(data["amount"]),
            "note": data.get("note", ""),
        }
    except (KeyError, TypeError, ValueError):
        return jsonify({"error": "category and numeric amount required"}), 400
    db.expenses.insert_one(doc)
    return jsonify({"message": "expense added"}), 201


@bp.route("/trips/<trip_id>/budget-status", methods=["GET"])
@token_required
def budget_status(trip_id):
    spent = {}
    for e in db.expenses.find({"trip_id": trip_id}):
        spent[e["category"]] = spent.get(e["category"], 0) + e["amount"]
    return jsonify({"spent_by_category": spent, "total_spent": sum(spent.values())})
