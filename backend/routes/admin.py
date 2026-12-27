"""
routes/admin.py  -  Admin panel API

Every route except /me needs an account whose user record has role = "admin".
Make the first admin with:  python make_admin.py you@example.com

GET    /api/admin/me                      {"is_admin": true/false}  (any logged-in user)
GET    /api/admin/stats                   counts, reports, recent admin actions
GET    /api/admin/users?q=&page=&limit=   list users with their trip/review counts
PUT    /api/admin/users/<id>/role         {"role": "admin" | "user"}   (not your own account)
GET    /api/admin/places?q=&city=&category=&page=&limit=
POST   /api/admin/places                  add a place
PUT    /api/admin/places/<id>             edit a place
DELETE /api/admin/places/<id>             delete (refused while a trip uses it)
GET    /api/admin/reviews?page=&limit=    newest reviews, for moderation
DELETE /api/admin/reviews/<id>            remove a review

Every change is written to the admin_audit collection.
"""
import functools
import re
from datetime import datetime, timedelta, timezone

from bson import ObjectId
from flask import Blueprint, g, jsonify, request

from auth_utils import token_required
from extensions import db
from routes.reviews import refresh_place_aggregate

bp = Blueprint("admin", __name__, url_prefix="/api/admin")

MAX_LIMIT = 50
DEFAULT_LIMIT = 20
NAME_FIELDS = ("name", "full_name", "username", "first_name")


# ------------------------------------------------------------ helpers
def error(message, status=400):
    return jsonify({"error": message}), status


def valid_id(value):
    return isinstance(value, str) and ObjectId.is_valid(value)


def current_user_id():
    try:
        return ObjectId(g.user_id)
    except Exception:
        return None


def is_admin(user_id):
    uid = current_user_id() if user_id is None else user_id
    if uid is None:
        return False
    user = db.users.find_one({"_id": uid}, {"role": 1})
    return bool(user) and user.get("role") == "admin"


def admin_required(view):
    """Login required AND the account must have role 'admin'."""
    @token_required
    @functools.wraps(view)
    def wrapper(*args, **kwargs):
        if not is_admin(current_user_id()):
            return error("Admin access required.", 403)
        return view(*args, **kwargs)
    return wrapper


def paging():
    """(page, limit) from the query string. Raises ValueError when not numbers."""
    page = max(1, int(request.args.get("page", 1)))
    limit = min(MAX_LIMIT, max(1, int(request.args.get("limit", DEFAULT_LIMIT))))
    return page, limit


def iso(value):
    return value.isoformat() if isinstance(value, datetime) else None


def display_name(user):
    for field in NAME_FIELDS:
        value = (user or {}).get(field)
        if isinstance(value, str) and value.strip():
            return value.strip()[:60]
    return None


def contains(text):
    """Case-insensitive 'contains' filter that treats the text literally."""
    return {"$regex": re.escape(text.strip()[:60]), "$options": "i"}


def audit(action, target, detail=None):
    db.admin_audit.insert_one({
        "admin_id": current_user_id(), "action": action, "target": target,
        "detail": detail, "at": datetime.now(timezone.utc),
    })


def counts_by(collection, field, ids):
    """{id: how many documents point at it}"""
    rows = db[collection].aggregate([
        {"$match": {field: {"$in": ids}}},
        {"$group": {"_id": f"${field}", "n": {"$sum": 1}}},
    ])
    return {r["_id"]: r["n"] for r in rows}


# ------------------------------------------------------------ who am I
@bp.get("/me")
@token_required
def admin_me():
    return jsonify({"is_admin": is_admin(current_user_id())}), 200


# ------------------------------------------------------------ dashboard
@bp.get("/stats")
@admin_required
def stats():
    week_ago = datetime.now(timezone.utc) - timedelta(days=7)

    histogram = {str(i): 0 for i in range(1, 6)}
    for row in db.reviews.aggregate([{"$group": {"_id": "$rating", "n": {"$sum": 1}}}]):
        key = str(int(row["_id"]))
        if key in histogram:
            histogram[key] = row["n"]
    review_total = sum(histogram.values())
    average = (round(sum(int(k) * n for k, n in histogram.items()) / review_total, 2)
               if review_total else None)

    top_rows = list(db.trip_places.aggregate([
        {"$group": {"_id": "$place_id", "n": {"$sum": 1}}},
        {"$sort": {"n": -1}}, {"$limit": 10},
    ]))
    names = {p["_id"]: p for p in db.places.find(
        {"_id": {"$in": [r["_id"] for r in top_rows]}}, {"name": 1, "city": 1})}
    top_places = [{
        "name": names.get(r["_id"], {}).get("name", "Deleted place"),
        "city": names.get(r["_id"], {}).get("city"),
        "trips": r["n"],
    } for r in top_rows]

    categories = [{"name": r["_id"], "count": r["n"]} for r in db.places.aggregate([
        {"$match": {"category": {"$type": "string", "$ne": ""}}},
        {"$group": {"_id": "$category", "n": {"$sum": 1}}},
        {"$sort": {"n": -1}}, {"$limit": 8},
    ])]

    recent = list(db.admin_audit.find().sort([("at", -1), ("_id", -1)]).limit(8))
    admin_names = {u["_id"]: display_name(u) or "Admin" for u in db.users.find(
        {"_id": {"$in": [a["admin_id"] for a in recent]}}, {f: 1 for f in NAME_FIELDS})}

    return jsonify({
        "counts": {
            "users": db.users.count_documents({}),
            "admins": db.users.count_documents({"role": "admin"}),
            "new_users_7d": db.users.count_documents({"created_at": {"$gte": week_ago}}),
            "places": db.places.count_documents({}),
            "trips": db.trips.count_documents({}),
            "reviews": review_total,
            "group_expenses": db.group_expenses.count_documents({}),
        },
        "average_review": average,
        "review_histogram": histogram,
        "top_places": top_places,
        "places_by_category": categories,
        "recent_actions": [{
            "admin": admin_names.get(a["admin_id"], "Admin"),
            "action": a["action"], "target": a.get("target"), "at": iso(a.get("at")),
        } for a in recent],
    }), 200


# ------------------------------------------------------------ users
@bp.get("/users")
@admin_required
def list_users():
    try:
        page, limit = paging()
    except ValueError:
        return error("page and limit must be numbers.")

    query = {}
    q = (request.args.get("q") or "").strip()
    if q:
        query["$or"] = [{f: contains(q)} for f in (*NAME_FIELDS, "email")]

    total = db.users.count_documents(query)
    users = list(db.users.find(query).sort([("created_at", -1), ("_id", -1)])
                 .skip((page - 1) * limit).limit(limit))
    ids = [u["_id"] for u in users]
    trips, reviews = counts_by("trips", "user_id", ids), counts_by("reviews", "user_id", ids)

    return jsonify({
        "total": total, "page": page,
        "users": [{
            "id": str(u["_id"]),
            "name": display_name(u),
            "email": u.get("email"),
            "role": u.get("role", "user"),
            "created_at": iso(u.get("created_at")),
            "trips": trips.get(u["_id"], 0),
            "reviews": reviews.get(u["_id"], 0),
        } for u in users],
    }), 200


@bp.put("/users/<user_id>/role")
@admin_required
def set_role(user_id):
    if not valid_id(user_id):
        return error("Invalid user ID.")
    data = request.get_json(silent=True)
    role = data.get("role") if isinstance(data, dict) else None
    if role not in ("admin", "user"):
        return error('Role must be "admin" or "user".')
    target = ObjectId(user_id)
    if target == current_user_id():
        return error("You cannot change your own role.")
    user = db.users.find_one({"_id": target}, {f: 1 for f in NAME_FIELDS})
    if not user:
        return error("User not found.", 404)
    db.users.update_one({"_id": target}, {"$set": {"role": role}})
    audit("set_role", display_name(user) or user_id, role)   # name or id, never the email
    return jsonify({"ok": True, "message": f"Role set to {role}."}), 200


# ------------------------------------------------------------ places
def number(value, low, high, allow_low=True):
    """A real number in range, or None when invalid (bool and NaN are rejected)."""
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    if value != value or value in (float("inf"), float("-inf")):
        return None
    if value < low or value > high or (not allow_low and value == low):
        return None
    return value


def clean_place(data, creating):
    """Returns (fields to save, error message)."""
    out = {}
    if "name" in data or creating:
        name = data.get("name")
        if not isinstance(name, str) or not 1 <= len(name.strip()) <= 120:
            return None, "Name must be 1 to 120 characters."
        out["name"] = " ".join(name.split())
    for field, limit in (("city", 60), ("category", 40)):
        if field in data:
            value = data[field]
            if value is None or value == "":
                out[field] = None
            elif isinstance(value, str) and len(value.strip()) <= limit:
                out[field] = " ".join(value.split())
            else:
                return None, f"{field.capitalize()} must be text up to {limit} characters."
    rules = (
        ("entrance_fee_inr", 0, 100000, True, "Entrance fee must be between 0 and 100000."),
        ("time_needed_hrs", 0, 48, False, "Time needed must be more than 0 and at most 48 hours."),
        ("rating", 0, 5, True, "Rating must be between 0 and 5."),
    )
    for field, low, high, allow_low, message in rules:
        if field in data:
            if data[field] is None or data[field] == "":
                out[field] = None
            elif number(data[field], low, high, allow_low) is None:
                return None, message
            else:
                out[field] = data[field]
    return out, None


def place_json(p, in_trips=0):
    return {
        "id": str(p["_id"]), "name": p.get("name"), "city": p.get("city"),
        "category": p.get("category"), "rating": p.get("rating"),
        "entrance_fee_inr": p.get("entrance_fee_inr"),
        "time_needed_hrs": p.get("time_needed_hrs"), "in_trips": in_trips,
    }


@bp.get("/places")
@admin_required
def list_places():
    try:
        page, limit = paging()
    except ValueError:
        return error("page and limit must be numbers.")
    query = {}
    if (request.args.get("q") or "").strip():
        query["name"] = contains(request.args["q"])
    for field in ("city", "category"):
        if (request.args.get(field) or "").strip():
            query[field] = contains(request.args[field])

    total = db.places.count_documents(query)
    places = list(db.places.find(query).sort([("name", 1), ("_id", 1)])
                  .skip((page - 1) * limit).limit(limit))
    used = counts_by("trip_places", "place_id", [p["_id"] for p in places])
    return jsonify({"total": total, "page": page,
                    "places": [place_json(p, used.get(p["_id"], 0)) for p in places]}), 200


@bp.post("/places")
@admin_required
def create_place():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("A valid JSON request body is required.")
    fields, problem = clean_place(data, creating=True)
    if problem:
        return error(problem)
    if db.places.find_one({"name": fields["name"], "city": fields.get("city")}, {"_id": 1}):
        return error("A place with this name and city already exists.", 409)
    fields["created_at"] = datetime.now(timezone.utc)
    fields["added_by_admin"] = True
    result = db.places.insert_one(fields)
    audit("create_place", fields["name"])
    return jsonify({"ok": True, "id": str(result.inserted_id), "message": "Place added."}), 201


@bp.put("/places/<place_id>")
@admin_required
def edit_place(place_id):
    if not valid_id(place_id):
        return error("Invalid place ID.")
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("A valid JSON request body is required.")
    pid = ObjectId(place_id)
    place = db.places.find_one({"_id": pid}, {"name": 1})
    if not place:
        return error("Place not found.", 404)
    fields, problem = clean_place(data, creating=False)
    if problem:
        return error(problem)
    if not fields:
        return error("Nothing to change.")
    db.places.update_one({"_id": pid}, {"$set": fields})
    audit("edit_place", place.get("name"), ", ".join(sorted(fields)))
    return jsonify({"ok": True, "message": "Place updated."}), 200


@bp.delete("/places/<place_id>")
@admin_required
def delete_place(place_id):
    if not valid_id(place_id):
        return error("Invalid place ID.")
    pid = ObjectId(place_id)
    place = db.places.find_one({"_id": pid}, {"name": 1})
    if not place:
        return error("Place not found.", 404)
    used = db.trip_places.count_documents({"place_id": pid})
    if used:
        return error(f"This place is in {used} trip(s), so it cannot be deleted.", 409)
    db.reviews.delete_many({"place_id": pid})
    db.places.delete_one({"_id": pid})
    audit("delete_place", place.get("name"))
    return jsonify({"ok": True, "message": "Place deleted."}), 200


# ------------------------------------------------------------ reviews
@bp.get("/reviews")
@admin_required
def list_reviews():
    try:
        page, limit = paging()
    except ValueError:
        return error("page and limit must be numbers.")
    total = db.reviews.count_documents({})
    items = list(db.reviews.find().sort([("created_at", -1), ("_id", -1)])
                 .skip((page - 1) * limit).limit(limit))
    places = {p["_id"]: p.get("name") for p in db.places.find(
        {"_id": {"$in": [r["place_id"] for r in items]}}, {"name": 1})}
    users = {u["_id"]: display_name(u) for u in db.users.find(
        {"_id": {"$in": [r["user_id"] for r in items]}}, {f: 1 for f in NAME_FIELDS})}
    return jsonify({
        "total": total, "page": page,
        "reviews": [{
            "id": str(r["_id"]), "place_id": str(r["place_id"]),
            "place_name": places.get(r["place_id"], "Deleted place"),
            "user_name": users.get(r["user_id"]) or "Traveller",
            "rating": r["rating"], "comment": r.get("comment", ""),
            "created_at": iso(r.get("created_at")),
        } for r in items],
    }), 200


@bp.delete("/reviews/<review_id>")
@admin_required
def delete_review(review_id):
    if not valid_id(review_id):
        return error("Invalid review ID.")
    review = db.reviews.find_one({"_id": ObjectId(review_id)})
    if not review:
        return error("Review not found.", 404)
    db.reviews.delete_one({"_id": review["_id"]})
    refresh_place_aggregate(review["place_id"])
    place = db.places.find_one({"_id": review["place_id"]}, {"name": 1}) or {}
    audit("delete_review", place.get("name") or str(review["place_id"]))
    return jsonify({"ok": True, "message": "Review removed."}), 200