from datetime import datetime, timezone

from bson import ObjectId
from flask import Blueprint, g, jsonify, request

from auth_utils import token_required
from extensions import db

bp = Blueprint("auth", __name__, url_prefix="/api/auth")

_MAX_NAME_LENGTH = 80


def user_json(user):
    return {
        "id": str(user["_id"]),
        "name": user.get("name", ""),
        "email": user.get("email", ""),
    }


@bp.get("/me")
@token_required
def me():
    user = db.users.find_one({"_id": ObjectId(g.user_id)})
    if not user:
        return jsonify({"error": "User account was not found."}), 404
    return jsonify(user_json(user)), 200


@bp.put("/me")
@token_required
def update_me():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return jsonify({"error": "A valid JSON request body is required."}), 400

    name = data.get("name")
    if not isinstance(name, str) or not name.strip() or len(name.strip()) > _MAX_NAME_LENGTH:
        return jsonify({"error": f"Name must be between 1 and {_MAX_NAME_LENGTH} characters."}), 400

    db.users.update_one(
        {"_id": ObjectId(g.user_id)},
        {"$set": {"name": name.strip(), "updated_at": datetime.now(timezone.utc)}},
    )
    user = db.users.find_one({"_id": ObjectId(g.user_id)})
    return jsonify(user_json(user)), 200