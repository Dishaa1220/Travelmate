"""
routes/reviews.py  -  Reviews & ratings for places

GET    /api/places/<place_id>/reviews?page=1&limit=20   list + summary + my review
POST   /api/places/<place_id>/reviews                   add or update MY review
DELETE /api/places/<place_id>/reviews                   delete MY review

POST body: {"rating": 1-5, "comment": "optional text, max 500 characters"}

One review per user per place (a second POST edits the first).
After every change the place gets two extra fields, user_rating_avg and
user_rating_count, so the recommender can use real user ratings later.
"""
from datetime import datetime, timezone

from bson import ObjectId
from flask import Blueprint, g, jsonify, request
from pymongo import ASCENDING, DESCENDING
from pymongo.errors import DuplicateKeyError

from auth_utils import token_required
from extensions import db

bp = Blueprint("reviews", __name__, url_prefix="/api/places")

MAX_COMMENT = 500
MAX_LIMIT = 50
NAME_FIELDS = ("name", "full_name", "username", "first_name")  # never the email


def ensure_review_indexes():
    """Call once at startup. Safe to call again."""
    db.reviews.create_index(
        [("user_id", ASCENDING), ("place_id", ASCENDING)], unique=True
    )
    db.reviews.create_index([("place_id", ASCENDING), ("created_at", DESCENDING)])


def error(message, status=400):
    return jsonify({"error": message}), status


def valid_id(value):
    return isinstance(value, str) and ObjectId.is_valid(value)


def parse_rating(value):
    """Whole number 1-5 only. Returns None when invalid."""
    if isinstance(value, bool):
        return None
    if isinstance(value, float) and not value.is_integer():
        return None
    try:
        rating = int(value)
    except (TypeError, ValueError):
        return None
    return rating if 1 <= rating <= 5 else None


def display_name(user):
    for field in NAME_FIELDS:
        value = (user or {}).get(field)
        if isinstance(value, str) and value.strip():
            return value.strip()[:40]
    return "Traveller"


def rating_summary(place_id):
    counts = {str(i): 0 for i in range(1, 6)}
    rows = db.reviews.aggregate([
        {"$match": {"place_id": place_id}},
        {"$group": {"_id": "$rating", "n": {"$sum": 1}}},
    ])
    for row in rows:
        key = str(int(row["_id"]))
        if key in counts:
            counts[key] = row["n"]
    total = sum(counts.values())
    average = (
        round(sum(int(k) * n for k, n in counts.items()) / total, 1) if total else None
    )
    return {"average": average, "count": total, "histogram": counts}


def refresh_place_aggregate(place_id):
    summary = rating_summary(place_id)
    db.places.update_one(
        {"_id": place_id},
        {"$set": {
            "user_rating_avg": summary["average"],
            "user_rating_count": summary["count"],
        }},
    )
    return summary


def review_json(review, names, me):
    created = review.get("created_at")
    return {
        "id": str(review["_id"]),
        "user_name": names.get(review["user_id"], "Traveller"),
        "rating": review["rating"],
        "comment": review.get("comment", ""),
        "created_at": created.isoformat() if isinstance(created, datetime) else None,
        "mine": review["user_id"] == me,
    }


def load_place(place_id):
    """Returns ObjectId of an existing place, or None."""
    if not valid_id(place_id):
        return None
    pid = ObjectId(place_id)
    return pid if db.places.find_one({"_id": pid}, {"_id": 1}) else None


@bp.get("/<place_id>/reviews")
@token_required
def list_reviews(place_id):
    if not valid_id(place_id):
        return error("Invalid place ID.")
    pid = load_place(place_id)
    if pid is None:
        return error("Place not found.", 404)

    try:
        page = max(1, int(request.args.get("page", 1)))
        limit = min(MAX_LIMIT, max(1, int(request.args.get("limit", 20))))
    except ValueError:
        return error("page and limit must be numbers.")

    me = ObjectId(g.user_id)
    items = list(
        db.reviews.find({"place_id": pid})
        .sort([("created_at", -1), ("_id", -1)])
        .skip((page - 1) * limit)
        .limit(limit)
    )

    user_ids = list({r["user_id"] for r in items})
    projection = {field: 1 for field in NAME_FIELDS}
    names = {
        u["_id"]: display_name(u)
        for u in db.users.find({"_id": {"$in": user_ids}}, projection)
    }

    mine = db.reviews.find_one({"place_id": pid, "user_id": me})
    return jsonify({
        "summary": rating_summary(pid),
        "reviews": [review_json(r, names, me) for r in items],
        "my_review": review_json(mine, {me: "You"}, me) if mine else None,
        "page": page,
    }), 200


@bp.post("/<place_id>/reviews")
@token_required
def save_review(place_id):
    if not valid_id(place_id):
        return error("Invalid place ID.")
    pid = load_place(place_id)
    if pid is None:
        return error("Place not found.", 404)

    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("A valid JSON request body is required.")

    rating = parse_rating(data.get("rating"))
    if rating is None:
        return error("Rating must be a whole number from 1 to 5.")

    comment = data.get("comment", "")
    if comment is None:
        comment = ""
    if not isinstance(comment, str):
        return error("Comment must be text.")
    comment = comment.strip()
    if len(comment) > MAX_COMMENT:
        return error(f"Comment cannot exceed {MAX_COMMENT} characters.")

    me = ObjectId(g.user_id)
    now = datetime.now(timezone.utc)
    try:
        db.reviews.update_one(
            {"user_id": me, "place_id": pid},
            {
                "$set": {"rating": rating, "comment": comment, "updated_at": now},
                "$setOnInsert": {"created_at": now},
            },
            upsert=True,
        )
    except DuplicateKeyError:
        return error("Please try again.", 409)

    summary = refresh_place_aggregate(pid)
    return jsonify({"ok": True, "message": "Review saved.", "summary": summary}), 200


@bp.delete("/<place_id>/reviews")
@token_required
def delete_review(place_id):
    if not valid_id(place_id):
        return error("Invalid place ID.")
    pid = load_place(place_id)
    if pid is None:
        return error("Place not found.", 404)

    result = db.reviews.delete_one({"user_id": ObjectId(g.user_id), "place_id": pid})
    if result.deleted_count == 0:
        return error("You have not reviewed this place.", 404)

    summary = refresh_place_aggregate(pid)
    return jsonify({"ok": True, "message": "Review deleted.", "summary": summary}), 200