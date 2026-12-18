from flask import Blueprint, jsonify, request

from auth_utils import token_required
from extensions import get_recommender

bp = Blueprint("recommend", __name__, url_prefix="/api")


@bp.get("/recommend")
@token_required
def recommend():
    q = request.args.get("q", "").strip()
    if not q:
        return jsonify([])
    top_n = min(request.args.get("top_n", 5, type=int), 20)
    results = get_recommender().recommend(
        q,
        top_n=top_n,
        city=request.args.get("city") or None,
        category=request.args.get("category") or None,
        min_rating=request.args.get("min_rating", type=float),
    )
    return jsonify(results)