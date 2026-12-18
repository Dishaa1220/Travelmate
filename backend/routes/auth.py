import re
from datetime import datetime, timezone

from bson import ObjectId
from flask import Blueprint, g, jsonify, request
from pymongo.errors import DuplicateKeyError
from werkzeug.security import check_password_hash, generate_password_hash

from auth_utils import create_token, token_required
from extensions import db

bp = Blueprint("auth", __name__, url_prefix="/api/auth")

_EMAIL_RE = re.compile(r"^[^\s@]+@[^\s@]+\.[^\s@]+$")
_MIN_PASSWORD_LENGTH = 8
_MAX_PASSWORD_LENGTH = 128
_MAX_NAME_LENGTH = 80


def user_json(user):
    """Return only public profile fields; never expose password hashes."""
    return {
        "id": str(user["_id"]),
        "name": user.get("name", ""),
        "email": user.get("email", ""),
    }


@bp.post("/register")
def register():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return jsonify({"error": "A valid JSON request body is required."}), 400

    name = data.get("name")
    email = data.get("email")
    password = data.get("password")

    if not all(isinstance(value, str) for value in (name, email, password)):
        return jsonify({"error": "Name, email and password are required."}), 400

    name = name.strip()
    email = email.strip().lower()

    if not name or len(name) > _MAX_NAME_LENGTH:
        return jsonify({"error": f"Name must be between 1 and {_MAX_NAME_LENGTH} characters."}), 400
    if len(email) > 254 or not _EMAIL_RE.fullmatch(email):
        return jsonify({"error": "Enter a valid email address."}), 400
    if len(password) < _MIN_PASSWORD_LENGTH or len(password) > _MAX_PASSWORD_LENGTH:
        return jsonify({
            "error": f"Password must be between {_MIN_PASSWORD_LENGTH} and {_MAX_PASSWORD_LENGTH} characters."
        }), 400

    if db.users.find_one({"email": email}, {"_id": 1}):
        return jsonify({"error": "This email is already registered."}), 409

    user = {
        "name": name,
        "email": email,
        "password_hash": generate_password_hash(password),
        "role": "user",
        "created_at": datetime.now(timezone.utc),
        "updated_at": datetime.now(timezone.utc),
    }

    try:
        result = db.users.insert_one(user)
    except DuplicateKeyError:
        return jsonify({"error": "This email is already registered."}), 409

    user["_id"] = result.inserted_id
    return jsonify({
        "token": create_token(user["_id"]),
        "user": user_json(user),
    }), 201


@bp.post("/login")
def login():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return jsonify({"error": "A valid JSON request body is required."}), 400

    email = data.get("email")
    password = data.get("password")
    if not isinstance(email, str) or not isinstance(password, str) or not email.strip() or not password:
        return jsonify({"error": "Email and password are required."}), 400

    user = db.users.find_one({"email": email.strip().lower()})
    password_hash = user.get("password_hash") if user else None

    if not user or not password_hash or not check_password_hash(password_hash, password):
        return jsonify({"error": "Wrong email or password."}), 401

    return jsonify({
        "token": create_token(user["_id"]),
        "user": user_json(user),
    }), 200


@bp.get("/me")
@token_required
def me():
    if not ObjectId.is_valid(g.user_id):
        return jsonify({"error": "Invalid user session. Please log in again."}), 401

    user = db.users.find_one({"_id": ObjectId(g.user_id)})
    if not user:
        return jsonify({"error": "User account was not found."}), 404

    return jsonify(user_json(user)), 200


@bp.put("/me")
@token_required
def update_me():
    if not ObjectId.is_valid(g.user_id):
        return jsonify({"error": "Invalid user session. Please log in again."}), 401

    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return jsonify({"error": "A valid JSON request body is required."}), 400

    # Only explicitly supported profile fields can be changed here.
    updates = {}
    if "name" in data:
        name = data["name"]
        if not isinstance(name, str):
            return jsonify({"error": "Name must be text."}), 400
        name = name.strip()
        if not name or len(name) > _MAX_NAME_LENGTH:
            return jsonify({"error": f"Name must be between 1 and {_MAX_NAME_LENGTH} characters."}), 400
        updates["name"] = name

    if "email" in data:
        email = data["email"]
        if not isinstance(email, str):
            return jsonify({"error": "Email must be text."}), 400
        email = email.strip().lower()
        if len(email) > 254 or not _EMAIL_RE.fullmatch(email):
            return jsonify({"error": "Enter a valid email address."}), 400
        existing = db.users.find_one({
            "email": email,
            "_id": {"$ne": ObjectId(g.user_id)},
        }, {"_id": 1})
        if existing:
            return jsonify({"error": "That email address is already in use."}), 409
        updates["email"] = email

    if not updates:
        return jsonify({"error": "Provide a name or email to update."}), 400

    updates["updated_at"] = datetime.now(timezone.utc)
    try:
        db.users.update_one(
            {"_id": ObjectId(g.user_id)},
            {"$set": updates},
        )
    except DuplicateKeyError:
        return jsonify({"error": "That email address is already in use."}), 409

    user = db.users.find_one({"_id": ObjectId(g.user_id)})
    if not user:
        return jsonify({"error": "User account was not found."}), 404

    return jsonify(user_json(user)), 200
