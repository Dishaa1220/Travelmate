from datetime import datetime, timezone

from bson import ObjectId
from flask import Blueprint, jsonify, request

from extensions import db
from fb_auth import uid_from_request

chat_bp = Blueprint("chat", __name__, url_prefix="/api/chat")

messages_col = db["companion_messages"]
requests_col = db["companion_requests"]
messages_col.create_index([("request_id", 1), ("_id", 1)])

MAX_LENGTH = 1000


def check_access(request_id):
    """Return (uid, None) if the caller may use this chat, else (None, error)."""
    uid = uid_from_request()
    if not uid:
        return None, (jsonify({"error": "Unauthorized"}), 401)
    if not ObjectId.is_valid(request_id):
        return None, (jsonify({"error": "Invalid chat id."}), 400)

    # Only the two people in an ACCEPTED request can read or send.
    allowed = requests_col.find_one({
        "_id": ObjectId(request_id),
        "status": "accepted",
        "$or": [{"from_user": uid}, {"to_user": uid}],
    })
    if not allowed:
        return None, (jsonify({"error": "Chat opens only after the request is accepted."}), 403)
    return uid, None


def message_view(m, uid):
    return {
        "id": str(m["_id"]),
        "text": m["text"],
        "mine": m["sender"] == uid,
        # PyMongo returns UTC times without a zone, so mark them as UTC.
        "sent_at": m["created_at"].replace(tzinfo=timezone.utc).isoformat(),
    }


@chat_bp.route("/<request_id>/messages", methods=["GET"])
def get_messages(request_id):
    uid, error = check_access(request_id)
    if error:
        return error

    query = {"request_id": request_id}
    after = request.args.get("after")
    if after and ObjectId.is_valid(after):
        query["_id"] = {"$gt": ObjectId(after)}
        found = list(messages_col.find(query).sort("_id", 1).limit(100))
    else:
        # First load: the latest 100, returned oldest first.
        found = list(messages_col.find(query).sort("_id", -1).limit(100))[::-1]

    return jsonify([message_view(m, uid) for m in found]), 200


@chat_bp.route("/<request_id>/messages", methods=["POST"])
def send_message(request_id):
    uid, error = check_access(request_id)
    if error:
        return error

    text = str((request.get_json(silent=True) or {}).get("text") or "").strip()
    if not text:
        return jsonify({"error": "Message is empty."}), 400
    if len(text) > MAX_LENGTH:
        return jsonify({"error": "Message is too long."}), 400

    doc = {
        "request_id": request_id,
        "sender": uid,
        "text": text,
        "created_at": datetime.now(timezone.utc),
    }
    doc["_id"] = messages_col.insert_one(doc).inserted_id
    return jsonify(message_view(doc, uid)), 201