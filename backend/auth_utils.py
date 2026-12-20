from datetime import datetime, timezone
from functools import wraps

from flask import g, jsonify
from pymongo.errors import DuplicateKeyError

from extensions import db
from fb_auth import claims_from_request


def _get_or_create_user(claims):
    """Map a Firebase user to a document in db.users and return its _id."""
    uid = claims["uid"]
    email = (claims.get("email") or "").strip().lower()
    name = (claims.get("name") or "").strip() or (
        email.split("@")[0] if email else "Traveller"
    )
    now = datetime.now(timezone.utc)

    user = db.users.find_one({"firebase_uid": uid}, {"_id": 1})
    if user:
        return user["_id"]

    # An account from the old login with the same email: link it, so its trips are kept.
    if email:
        old = db.users.find_one_and_update(
            {"email": email, "firebase_uid": {"$exists": False}},
            {"$set": {"firebase_uid": uid, "updated_at": now}},
            projection={"_id": 1},
        )
        if old:
            return old["_id"]

    try:
        result = db.users.insert_one({
            "firebase_uid": uid,
            "name": name,
            "email": email,
            "role": "user",
            "created_at": now,
            "updated_at": now,
        })
        return result.inserted_id
    except DuplicateKeyError:
        # Two first requests arrived at once; the other one created it.
        user = db.users.find_one({"firebase_uid": uid}, {"_id": 1})
        return user["_id"] if user else None


def token_required(fn):
    """Requires a valid Firebase ID token. Sets g.user_id (MongoDB _id as text)."""
    @wraps(fn)
    def wrapper(*args, **kwargs):
        claims = claims_from_request()
        if not claims:
            return jsonify({"error": "Your session has expired. Please log in again."}), 401

        user_id = _get_or_create_user(claims)
        if user_id is None:
            return jsonify({"error": "Could not load your account."}), 401

        g.user_id = str(user_id)
        g.firebase_uid = claims["uid"]
        return fn(*args, **kwargs)
    return wrapper