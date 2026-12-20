import os

import firebase_admin
from firebase_admin import auth, credentials
from flask import request

_cred_path = os.getenv(
    "FIREBASE_CREDENTIALS",
    os.path.join(os.path.dirname(__file__), "firebase-service-account.json"),
)

if not firebase_admin._apps:
    firebase_admin.initialize_app(credentials.Certificate(_cred_path))


def claims_from_request():
    """Return the verified Firebase token claims (uid, email, name...), or None."""
    header = request.headers.get("Authorization", "")
    if not header.startswith("Bearer "):
        print("AUTH DEBUG: no Bearer token in request")
        return None
    try:
        return auth.verify_id_token(header[7:], clock_skew_seconds=10)
    except Exception as e:
        print("AUTH DEBUG: token rejected ->", type(e).__name__, e)
        return None


def uid_from_request():
    """Return the Firebase UID of the caller, or None. Used by companions.py."""
    claims = claims_from_request()
    return claims["uid"] if claims else None