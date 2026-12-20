"""
routes/places_google.py  -  Hotel & restaurant recommendation endpoints

Registered in app.py as:
    from routes import ..., places_google
    app.register_blueprint(places_google.bp)

Endpoints (all need the login token):
    GET /api/places/hotels?lat=&lon=&tier=budget|standard|luxury&radius=5000
    GET /api/places/restaurants?lat=&lon=&tier=&radius=
    GET /api/places/search?q=vegetarian restaurants in Manali&lat=&lon=
    GET /api/places/photo?name=places/XXX/photos/YYY
"""
from flask import Blueprint, jsonify, request, Response

from auth_utils import token_required
import google_places as gp

bp = Blueprint("places_google", __name__, url_prefix="/api")

VALID_TIERS = {"budget", "standard", "luxury"}


def _coords():
    try:
        return float(request.args["lat"]), float(request.args["lon"])
    except (KeyError, ValueError):
        return None


def _common_args():
    tier = request.args.get("tier")
    if tier and tier not in VALID_TIERS:
        return None, None, "tier must be budget, standard or luxury"
    try:
        radius = min(int(request.args.get("radius", 5000)), 30000)
    except ValueError:
        return None, None, "radius must be a number"
    return tier, radius, None


def _nearby_endpoint(place_type):
    coords = _coords()
    if not coords:
        return jsonify({"error": "lat and lon are required numbers"}), 400
    tier, radius, err = _common_args()
    if err:
        return jsonify({"error": err}), 400
    try:
        results = gp.nearby(coords[0], coords[1], place_type, radius_m=radius, tier=tier)
    except gp.GoogleError as e:
        return jsonify({"error": str(e)}), 502
    return jsonify({"count": len(results), "places": results})


@bp.route("/places/hotels", methods=["GET"])
@token_required
def hotels():
    return _nearby_endpoint("lodging")


@bp.route("/places/restaurants", methods=["GET"])
@token_required
def restaurants():
    return _nearby_endpoint("restaurant")


@bp.route("/places/search", methods=["GET"])
@token_required
def search():
    q = (request.args.get("q") or "").strip()
    if not q or len(q) > 200:
        return jsonify({"error": "q is required (max 200 chars)"}), 400
    tier, _, err = _common_args()
    if err:
        return jsonify({"error": err}), 400
    coords = _coords()
    try:
        results = gp.text_search(
            q, coords[0] if coords else None, coords[1] if coords else None, tier=tier
        )
    except gp.GoogleError as e:
        return jsonify({"error": str(e)}), 502
    return jsonify({"count": len(results), "places": results})


@bp.route("/places/photo", methods=["GET"])
@token_required
def photo():
    name = request.args.get("name", "")
    # only allow genuine Google photo resource names
    if not (name.startswith("places/") and "/photos/" in name) or ".." in name:
        return jsonify({"error": "invalid photo name"}), 400
    try:
        data, ctype = gp.fetch_photo(name)
    except gp.GoogleError as e:
        return jsonify({"error": str(e)}), 502
    return Response(data, mimetype=ctype, headers={"Cache-Control": "public, max-age=86400"})