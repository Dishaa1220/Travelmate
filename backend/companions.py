from datetime import datetime, timezone

from bson import ObjectId
from flask import Blueprint, jsonify, request

from extensions import db
from fb_auth import uid_from_request as current_uid

companions_bp = Blueprint("companions", __name__, url_prefix="/api/companions")

profiles = db["companion_profiles"]
requests_col = db["companion_requests"]
try:
    profiles.create_index("user_id", unique=True)
except Exception as e:
    print("Warning: could not create the companion profiles index:", e)

def parse_date(s):
    try:
        return datetime.strptime(s, "%Y-%m-%d")
    except (TypeError, ValueError):
        return None


# ---------- matching ----------
def jaccard(a, b):
    a = {x.strip().lower() for x in a or []}
    b = {x.strip().lower() for x in b or []}
    return len(a & b) / len(a | b) if (a | b) else 0.0


def date_overlap(p1, p2):
    s1, e1 = parse_date(p1.get("start_date")), parse_date(p1.get("end_date"))
    s2, e2 = parse_date(p2.get("start_date")), parse_date(p2.get("end_date"))
    if not (s1 and e1 and s2 and e2):
        return 0.0
    overlap = (min(e1, e2) - max(s1, s2)).days + 1
    shortest = min((e1 - s1).days + 1, (e2 - s2).days + 1)
    return max(0.0, min(1.0, overlap / shortest)) if shortest > 0 else 0.0


def match_score(me, other):
    interests = jaccard(me.get("interests"), other.get("interests"))
    dates = date_overlap(me, other)
    budget = 1 - abs(me.get("budget_level", 2) - other.get("budget_level", 2)) / 2
    style = 1.0 if me.get("travel_style") == other.get("travel_style") else 0.0
    return round((0.40 * interests + 0.30 * dates + 0.15 * budget + 0.15 * style) * 100)


def public_view(p, score=None, status=None):
    return {
        "user_id": p["user_id"],
        "display_name": p.get("display_name", "Traveller"),
        "age": p.get("age"),
        "bio": p.get("bio", ""),
        "destination": p.get("destination"),
        "start_date": p.get("start_date"),
        "end_date": p.get("end_date"),
        "interests": p.get("interests", []),
        "travel_style": p.get("travel_style"),
        "budget_level": p.get("budget_level"),
        "score": score,
        "request_status": status,
    }


# ---------- profile ----------
@companions_bp.route("/profile", methods=["GET"])
def get_profile():
    uid = current_uid()
    if not uid:
        return jsonify({"error": "Unauthorized"}), 401
    p = profiles.find_one({"user_id": uid}, {"_id": 0, "updated_at": 0})
    return jsonify(p or {}), 200


@companions_bp.route("/profile", methods=["PUT"])
def save_profile():
    uid = current_uid()
    if not uid:
        return jsonify({"error": "Unauthorized"}), 401
    d = request.get_json(silent=True) or {}

    destination = (d.get("destination") or "").strip()
    name = (d.get("display_name") or "").strip()
    if not destination or not name:
        return jsonify({"error": "Name and destination are required."}), 400

    s, e = parse_date(d.get("start_date")), parse_date(d.get("end_date"))
    if not s or not e or e < s:
        return jsonify({"error": "Pick valid travel dates."}), 400

    age = d.get("age")
    if age is not None and (not isinstance(age, int) or age < 18 or age > 100):
        return jsonify({"error": "Age must be 18 or older."}), 400

    try:
        budget_level = int(d.get("budget_level", 2))
    except (TypeError, ValueError):
        budget_level = 2

    doc = {
        "user_id": uid,
        "display_name": name[:50],
        "age": age,
        "bio": (d.get("bio") or "")[:300],
        "destination": destination,
        "destination_lower": destination.lower(),
        "start_date": d["start_date"],
        "end_date": d["end_date"],
        "interests": [str(x)[:30] for x in (d.get("interests") or [])][:15],
        "travel_style": d.get("travel_style", "balanced"),
        "budget_level": budget_level,
        "open_to_match": bool(d.get("open_to_match", True)),
        "updated_at": datetime.now(timezone.utc),
    }
    profiles.update_one({"user_id": uid}, {"$set": doc}, upsert=True)
    return jsonify({"message": "Profile saved"}), 200


# ---------- matches ----------
@companions_bp.route("/matches", methods=["GET"])
def matches():
    uid = current_uid()
    if not uid:
        return jsonify({"error": "Unauthorized"}), 401
    me = profiles.find_one({"user_id": uid})
    if not me:
        return jsonify({"error": "Create your profile first."}), 400

    candidates = profiles.find({
        "user_id": {"$ne": uid},
        "open_to_match": True,
        "destination_lower": me["destination_lower"],
    })

    status_map = {}
    for r in requests_col.find({"$or": [{"from_user": uid}, {"to_user": uid}]}):
        other = r["to_user"] if r["from_user"] == uid else r["from_user"]
        status_map[other] = r["status"]

    results = [
        public_view(c, match_score(me, c), status_map.get(c["user_id"]))
        for c in candidates
    ]
    results.sort(key=lambda x: x["score"], reverse=True)
    return jsonify(results[:50]), 200


# ---------- connect requests ----------
@companions_bp.route("/requests", methods=["POST"])
def send_request():
    uid = current_uid()
    if not uid:
        return jsonify({"error": "Unauthorized"}), 401
    to_user = (request.get_json(silent=True) or {}).get("to_user")
    if not to_user or to_user == uid:
        return jsonify({"error": "Invalid recipient."}), 400
    if not profiles.find_one({"user_id": to_user}):
        return jsonify({"error": "User not found."}), 404

    exists = requests_col.find_one({"$or": [
        {"from_user": uid, "to_user": to_user},
        {"from_user": to_user, "to_user": uid},
    ]})
    if exists:
        return jsonify({"error": "Request already exists."}), 409

    requests_col.insert_one({
        "from_user": uid, "to_user": to_user, "status": "pending",
        "created_at": datetime.now(timezone.utc),
    })
    return jsonify({"message": "Request sent"}), 201


@companions_bp.route("/requests", methods=["GET"])
def list_requests():
    uid = current_uid()
    if not uid:
        return jsonify({"error": "Unauthorized"}), 401

    def build(query, other_field):
        out = []
        for r in requests_col.find(query).sort("created_at", -1):
            p = profiles.find_one({"user_id": r[other_field]})
            if p:
                item = public_view(p, status=r["status"])
                item["request_id"] = str(r["_id"])
                out.append(item)
        return out

    return jsonify({
        "incoming": build({"to_user": uid}, "from_user"),
        "outgoing": build({"from_user": uid}, "to_user"),
    }), 200


@companions_bp.route("/requests/<request_id>", methods=["PATCH"])
def respond(request_id):
    uid = current_uid()
    if not uid:
        return jsonify({"error": "Unauthorized"}), 401
    action = (request.get_json(silent=True) or {}).get("action")
    if action not in ("accept", "reject"):
        return jsonify({"error": "action must be accept or reject"}), 400
    try:
        oid = ObjectId(request_id)
    except Exception:
        return jsonify({"error": "Invalid id."}), 400

    res = requests_col.update_one(
        {"_id": oid, "to_user": uid, "status": "pending"},
        {"$set": {"status": "accepted" if action == "accept" else "rejected"}},
    )
    if res.matched_count == 0:
        return jsonify({"error": "Request not found."}), 404
    return jsonify({"message": f"Request {action}ed"}), 200