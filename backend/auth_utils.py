import os
from datetime import datetime, timedelta, timezone
from functools import wraps

import jwt
from dotenv import load_dotenv
from flask import g, jsonify, request

load_dotenv()


def _secret_key():
    secret = os.getenv("SECRET_KEY")
    if not secret or len(secret) < 32:
        raise RuntimeError(
            "SECRET_KEY must be set in backend/.env and contain at least 32 characters."
        )
    return secret


def create_token(user_id):
    now = datetime.now(timezone.utc)
    payload = {
        "sub": str(user_id),
        "iat": now,
        "exp": now + timedelta(days=7),
    }
    return jwt.encode(payload, _secret_key(), algorithm="HS256")


def token_required(f):
    """Require a valid, unexpired Bearer JWT and expose its user id as g.user_id."""
    @wraps(f)
    def wrapper(*args, **kwargs):
        header = request.headers.get("Authorization", "")
        scheme, _, token = header.partition(" ")
        if scheme.lower() != "bearer" or not token.strip():
            return jsonify({"error": "Authentication required. Please log in."}), 401

        try:
            data = jwt.decode(
                token.strip(),
                _secret_key(),
                algorithms=["HS256"],
                options={"require": ["sub", "iat", "exp"]},
            )
            g.user_id = data["sub"]
        except jwt.ExpiredSignatureError:
            return jsonify({"error": "Session expired. Please log in again."}), 401
        except (jwt.InvalidTokenError, RuntimeError, KeyError, TypeError, ValueError):
            return jsonify({"error": "Invalid authentication token."}), 401

        return f(*args, **kwargs)
    return wrapper
