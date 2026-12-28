from datetime import datetime, date, time, timezone

from bson import ObjectId
from flask import Blueprint, g, jsonify, request
from pymongo.errors import DuplicateKeyError

from auth_utils import token_required
from extensions import db
from geo_utils import city_coords
from services.wikimedia_image_service import add_images

bp = Blueprint("trips", __name__, url_prefix="/api/trips")

MAX_TRIP_NAME_LENGTH = 100


def valid_object_id(value):
    return isinstance(value, str) and ObjectId.is_valid(value)


def own_trip(trip_id):
    """Return a trip only when it belongs to the logged-in user."""
    if not valid_object_id(trip_id):
        return None

    return db.trips.find_one({
        "_id": ObjectId(trip_id),
        "user_id": ObjectId(g.user_id),
    })


def date_str(value):
    if value is None:
        return None

    if isinstance(value, datetime):
        return value.date().isoformat()

    if isinstance(value, date):
        return value.isoformat()

    return None


def parse_date(value):
    """Parse an optional YYYY-MM-DD date."""
    if value in (None, ""):
        return None

    if not isinstance(value, str):
        raise ValueError("Date must be text.")

    parsed = date.fromisoformat(value)

    if parsed.isoformat() != value:
        raise ValueError("Invalid date format.")

    return datetime.combine(parsed, time.min, tzinfo=timezone.utc)


def json_error(message, status=400):
    return jsonify({"error": message}), status


def place_coords(place):
    """Return (lat, lon): the place's own coordinates if it has them,
    otherwise the coordinates of its city. (None, None) if neither is known."""
    lat = place.get("latitude", place.get("lat"))
    lon = place.get("longitude", place.get("lon", place.get("lng")))

    try:
        lat, lon = float(lat), float(lon)
        if -90 <= lat <= 90 and -180 <= lon <= 180:
            return lat, lon
    except (TypeError, ValueError):
        pass

    found = city_coords(place.get("city"))
    return found if found else (None, None)


def rewrite_day_order(trip_id, day_number, ordered_ids):
    """
    Rewrite visit_order safely.

    Temporary negative values avoid collisions if the database has
    a unique index on trip_id + day_number + visit_order.
    """
    for index, item_id in enumerate(ordered_ids, start=1):
        db.trip_places.update_one(
            {
                "_id": item_id,
                "trip_id": trip_id,
                "day_number": day_number,
            },
            {"$set": {"visit_order": -index}},
        )

    for index, item_id in enumerate(ordered_ids, start=1):
        db.trip_places.update_one(
            {
                "_id": item_id,
                "trip_id": trip_id,
                "day_number": day_number,
            },
            {"$set": {"visit_order": index}},
        )


def compact_day_order(trip_id, day_number):
    """Remove gaps in visit_order after a destination is deleted."""
    remaining = list(
        db.trip_places.find({
            "trip_id": trip_id,
            "day_number": day_number,
        }).sort("visit_order", 1)
    )

    ordered_ids = [item["_id"] for item in remaining]
    rewrite_day_order(trip_id, day_number, ordered_ids)


@bp.get("")
@token_required
def list_trips():
    uid = ObjectId(g.user_id)
    output = []

    trips = db.trips.find({"user_id": uid}).sort("created_at", -1)

    for trip in trips:
        output.append({
            "id": str(trip["_id"]),
            "trip_name": trip.get("trip_name", "Untitled trip"),
            "start_date": date_str(trip.get("start_date")),
            "end_date": date_str(trip.get("end_date")),
            "place_count": db.trip_places.count_documents({
                "trip_id": trip["_id"],
            }),
        })

    return jsonify(output), 200


@bp.post("")
@token_required
def create_trip():
    data = request.get_json(silent=True)

    if not isinstance(data, dict):
        return json_error("A valid JSON request body is required.")

    name = data.get("trip_name")

    if not isinstance(name, str):
        return json_error("Trip name must be text.")

    name = name.strip()

    if not name:
        return json_error("Please enter a trip name.")

    if len(name) > MAX_TRIP_NAME_LENGTH:
        return json_error(
            f"Trip name cannot exceed {MAX_TRIP_NAME_LENGTH} characters."
        )

    try:
        start = parse_date(data.get("start_date"))
        end = parse_date(data.get("end_date"))
    except (ValueError, TypeError):
        return json_error("Dates must be valid YYYY-MM-DD dates.")

    if start and end and end < start:
        return json_error("End date cannot be before the start date.")

    now = datetime.now(timezone.utc)

    result = db.trips.insert_one({
        "user_id": ObjectId(g.user_id),
        "trip_name": name,
        "start_date": start,
        "end_date": end,
        "created_at": now,
        "updated_at": now,
    })

    return jsonify({
        "id": str(result.inserted_id),
        "trip_name": name,
        "start_date": date_str(start),
        "end_date": date_str(end),
    }), 201


@bp.get("/<trip_id>")
@token_required
def trip_detail(trip_id):
    trip = own_trip(trip_id)

    if not trip:
        return json_error("Trip not found.", 404)

    items = list(
        db.trip_places.find({"trip_id": trip["_id"]}).sort([
            ("day_number", 1),
            ("visit_order", 1),
        ])
    )

    place_ids = [item["place_id"] for item in items]

    places = {
        place["_id"]: place
        for place in db.places.find(
            {"_id": {"$in": place_ids}},
            {
                "name": 1,
                "city": 1,
                "state": 1,
                "category": 1,
                "rating": 1,
                "entrance_fee_inr": 1,
                "time_needed_hrs": 1,
                "latitude": 1,
                "longitude": 1,
                "lat": 1,
                "lon": 1,
                "lng": 1,
            },
        )
    }

    days = {}
    total_fee = 0

    for item in items:
        place = places.get(item["place_id"])

        if not place:
            continue

        fee = place.get("entrance_fee_inr") or 0

        if isinstance(fee, (int, float)):
            total_fee += fee

        day_number = item.get("day_number", 1)
        lat, lon = place_coords(place)

        days.setdefault(day_number, []).append({
            "id": str(item["_id"]),
            "place_id": str(place["_id"]),
            "name": place.get("name", "Unknown place"),
            "city": place.get("city"),
            "state": place.get("state"),
            "category": place.get("category"),
            "rating": place.get("rating"),
            "entrance_fee_inr": place.get("entrance_fee_inr"),
            "time_needed_hrs": place.get("time_needed_hrs"),
            "latitude": lat,
            "longitude": lon,
        })

    add_images([p for day_places in days.values() for p in day_places])

    return jsonify({
        "id": str(trip["_id"]),
        "trip_name": trip.get("trip_name", "Untitled trip"),
        "start_date": date_str(trip.get("start_date")),
        "end_date": date_str(trip.get("end_date")),
        "total_entry_fees": int(total_fee),
        "days": [
            {"day": day, "places": places_for_day}
            for day, places_for_day in sorted(days.items())
        ],
    }), 200


@bp.delete("/<trip_id>")
@token_required
def delete_trip(trip_id):
    trip = own_trip(trip_id)

    if not trip:
        return json_error("Trip not found.", 404)

    db.trip_places.delete_many({"trip_id": trip["_id"]})
    db.trips.delete_one({"_id": trip["_id"]})

    return jsonify({"ok": True}), 200


@bp.post("/<trip_id>/places")
@token_required
def add_place(trip_id):
    trip = own_trip(trip_id)

    if not trip:
        return json_error("Trip not found.", 404)

    data = request.get_json(silent=True)

    if not isinstance(data, dict):
        return json_error("A valid JSON request body is required.")

    place_id_value = data.get("place_id")
    day_value = data.get("day_number", 1)

    if not valid_object_id(place_id_value):
        return json_error("Invalid place ID.")

    if isinstance(day_value, bool):
        return json_error("Day number must be between 1 and 365.")

    try:
        day = int(day_value)
    except (TypeError, ValueError):
        return json_error("Day number must be a whole number.")

    if day < 1 or day > 365:
        return json_error("Day number must be between 1 and 365.")

    place_id = ObjectId(place_id_value)

    if not db.places.find_one({"_id": place_id}, {"_id": 1}):
        return json_error("Place not found.", 404)

    if db.trip_places.find_one({
        "trip_id": trip["_id"],
        "place_id": place_id,
    }):
        return json_error("This place is already in the trip.", 409)

    order = db.trip_places.count_documents({
        "trip_id": trip["_id"],
        "day_number": day,
    }) + 1

    try:
        db.trip_places.insert_one({
            "trip_id": trip["_id"],
            "place_id": place_id,
            "day_number": day,
            "visit_order": order,
        })
    except DuplicateKeyError:
        return json_error("This place is already in the trip.", 409)

    return jsonify({
        "ok": True,
        "message": f"Added to {trip['trip_name']} (Day {day}).",
    }), 201


@bp.put("/<trip_id>/places/reorder")
@token_required
def reorder_places(trip_id):
    """
    Reorder all destinations within one day.

    Request:
    {
        "day_number": 1,
        "place_ids": ["trip-place-id-1", "trip-place-id-2"]
    }

    The IDs are trip_places document IDs, not places collection IDs.
    """
    trip = own_trip(trip_id)

    if not trip:
        return json_error("Trip not found.", 404)

    data = request.get_json(silent=True)

    if not isinstance(data, dict):
        return json_error("A valid JSON request body is required.")

    day_value = data.get("day_number")
    place_ids = data.get("place_ids")

    if isinstance(day_value, bool):
        return json_error("Day number must be between 1 and 365.")

    try:
        day = int(day_value)
    except (TypeError, ValueError):
        return json_error("Day number must be a whole number.")

    if day < 1 or day > 365:
        return json_error("Day number must be between 1 and 365.")

    if not isinstance(place_ids, list) or not place_ids:
        return json_error("At least one destination ID is required.")

    if any(not valid_object_id(value) for value in place_ids):
        return json_error("One or more destination IDs are invalid.")

    if len(place_ids) != len(set(place_ids)):
        return json_error("Duplicate destination IDs are not allowed.")

    ordered_ids = [ObjectId(value) for value in place_ids]

    existing = list(
        db.trip_places.find({
            "trip_id": trip["_id"],
            "day_number": day,
        })
    )

    existing_ids = {item["_id"] for item in existing}

    if not existing:
        return json_error("No destinations were found for this day.", 404)

    if set(ordered_ids) != existing_ids:
        return json_error(
            "The destination list does not match this trip day."
        )

    rewrite_day_order(trip["_id"], day, ordered_ids)

    db.trips.update_one(
        {"_id": trip["_id"]},
        {"$set": {"updated_at": datetime.now(timezone.utc)}},
    )

    return jsonify({
        "ok": True,
        "message": "Destination order saved successfully.",
        "day_number": day,
    }), 200


@bp.put("/<trip_id>")
@token_required
def update_trip(trip_id):
    trip = own_trip(trip_id)

    if not trip:
        return jsonify({"error": "Trip not found."}), 404

    data = request.get_json(silent=True)

    if not isinstance(data, dict):
        return jsonify({"error": "A valid JSON request body is required."}), 400

    name = data.get("trip_name", trip.get("trip_name"))

    if not isinstance(name, str):
        return jsonify({"error": "Trip name must be text."}), 400

    name = name.strip()

    if not name:
        return jsonify({"error": "Please enter a trip name."}), 400

    if len(name) > 100:
        return jsonify({
            "error": "Trip name cannot exceed 100 characters."
        }), 400

    try:
        start = (
            parse_date(data["start_date"])
            if "start_date" in data
            else trip.get("start_date")
        )

        end = (
            parse_date(data["end_date"])
            if "end_date" in data
            else trip.get("end_date")
        )
    except (ValueError, TypeError):
        return jsonify({
            "error": "Dates must be valid YYYY-MM-DD dates."
        }), 400

    if start and end and end < start:
        return jsonify({
            "error": "End date cannot be before the start date."
        }), 400

    db.trips.update_one(
        {"_id": trip["_id"], "user_id": ObjectId(g.user_id)},
        {
            "$set": {
                "trip_name": name,
                "start_date": start,
                "end_date": end,
                "updated_at": datetime.now(timezone.utc),
            }
        },
    )

    return jsonify({
        "ok": True,
        "id": str(trip["_id"]),
        "trip_name": name,
        "start_date": date_str(start),
        "end_date": date_str(end),
        "message": "Trip updated successfully.",
    }), 200


@bp.delete("/<trip_id>/places/<tp_id>")
@token_required
def remove_place(trip_id, tp_id):
    trip = own_trip(trip_id)

    if not trip:
        return json_error("Trip not found.", 404)

    if not valid_object_id(tp_id):
        return json_error("Invalid trip-place ID.")

    trip_place = db.trip_places.find_one({
        "_id": ObjectId(tp_id),
        "trip_id": trip["_id"],
    })

    if not trip_place:
        return json_error("Place was not found in this trip.", 404)

    result = db.trip_places.delete_one({
        "_id": trip_place["_id"],
        "trip_id": trip["_id"],
    })

    if result.deleted_count == 0:
        return json_error("Place was not found in this trip.", 404)

    compact_day_order(
        trip["_id"],
        trip_place.get("day_number", 1),
    )

    return jsonify({"ok": True}), 200