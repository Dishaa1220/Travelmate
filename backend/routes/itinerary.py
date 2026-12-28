from datetime import datetime, timedelta
import traceback

from bson import ObjectId
from flask import Blueprint, g, jsonify, request

from auth_utils import token_required
from extensions import db, get_recommender
from itinerary_engine import PACE, generate_itinerary
from services.wikimedia_image_service import add_images



bp = Blueprint("itinerary", __name__, url_prefix="/api")


@bp.get("/destinations")
@token_required
def destinations():
    q = request.args.get("q", "")
    return jsonify(get_recommender().destinations(q, limit=10))


@bp.post("/itinerary/generate")
@token_required
def generate():
    data = request.get_json(silent=True) or {}

    destination = (data.get("destination") or "").strip()
    try:
        days = int(data.get("days"))
        people = int(data.get("people"))
    except (TypeError, ValueError):
        return jsonify({"error": "Days and number of people must be numbers."}), 400

    if not destination:
        return jsonify({"error": "Please choose a destination."}), 400
    if not 1 <= days <= 14:
        return jsonify({"error": "Days must be between 1 and 14."}), 400
    if not 1 <= people <= 50:
        return jsonify({"error": "People must be between 1 and 50."}), 400

    interests = [i for i in (data.get("interests") or []) if isinstance(i, str)]
    notes = str(data.get("notes") or "")[:200]
    pace = data.get("pace") if data.get("pace") in PACE else "moderate"

    budget = data.get("budget_total")
    try:
        budget = float(budget) if budget not in (None, "") else None
    except (TypeError, ValueError):
        return jsonify({"error": "Budget must be a number."}), 400
    if budget is not None and budget <= 0:
        budget = None

    try:
        result = generate_itinerary(get_recommender(), destination, days, people,
                                    interests, notes, budget, pace)
    except Exception as e:
        traceback.print_exc()
        return jsonify({"error": f"Could not build the itinerary: {e}"}), 500
    if not result["days"]:
        return jsonify({"error": f"No matching places found for \"{destination}\". "
                                 "Pick a destination from the suggestions."}), 404
    add_images([p for d in result["days"] for p in d["places"]])
    return jsonify(result)


@bp.post("/itinerary/save")
@token_required
def save_itinerary():
    data = request.get_json(silent=True) or {}
    name = (data.get("trip_name") or "").strip()
    days = data.get("days") or []

    if not name:
        return jsonify({"error": "Please enter a trip name."}), 400
    if not isinstance(days, list) or not days:
        return jsonify({"error": "The itinerary is empty."}), 400

    try:
        start = (datetime.strptime(data["start_date"], "%Y-%m-%d")
                 if data.get("start_date") else None)
        rows = []
        for day_no, d in enumerate(days, start=1):
            for order, p in enumerate(d.get("places", []), start=1):
                rows.append((day_no, order, ObjectId(p["place_id"])))
    except Exception:
        return jsonify({"error": "Invalid itinerary data."}), 400

    if not rows:
        return jsonify({"error": "The itinerary is empty."}), 400

    unique_ids = list({r[2] for r in rows})
    if db.places.count_documents({"_id": {"$in": unique_ids}}) != len(unique_ids):
        return jsonify({"error": "Some places no longer exist."}), 400

    budget = data.get("budget_total")
    trip_id = db.trips.insert_one({
        "user_id": ObjectId(g.user_id),
        "trip_name": name,
        "start_date": start,
        "end_date": start + timedelta(days=len(days) - 1) if start else None,
        "created_at": datetime.now(),
        "generated": True,
        "destination": data.get("destination"),
        "people": data.get("people"),
        "interests": data.get("interests") or [],
        "pace": data.get("pace"),
        "budget_total": budget if isinstance(budget, (int, float)) else None,
    }).inserted_id

    db.trip_places.insert_many([
        {"trip_id": trip_id, "place_id": pid, "day_number": day, "visit_order": order}
        for day, order, pid in rows
    ])
    return jsonify({"id": str(trip_id), "message": "Itinerary saved to My Trips."}), 201