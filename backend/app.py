
import os

from dotenv import load_dotenv
from flask import Flask, jsonify

load_dotenv()

from extensions import (
    check_database_connection,
    create_database_indexes,
    get_recommender,
)

from google_places import ensure_cache_index
from routes.reviews import ensure_review_indexes
from routes.group_expenses import ensure_group_indexes
from routes.notifications import ensure_notification_indexes

from routes import (
    auth,
    recommend,
    trips,
    itinerary,
    trip_tools,
    dynamic_itinerary,
    places_google,
    reviews,
    group_expenses,
    interests,
    assistant,
    admin,
    notifications,
    destination_interests
)

from companions import companions_bp
from chat import chat_bp

app = Flask(__name__)

# Register blueprints
app.register_blueprint(companions_bp)
app.register_blueprint(chat_bp)

app.register_blueprint(auth.bp)
app.register_blueprint(recommend.bp)
app.register_blueprint(trips.bp)
app.register_blueprint(itinerary.bp)
app.register_blueprint(trip_tools.bp)
app.register_blueprint(dynamic_itinerary.bp)
app.register_blueprint(places_google.bp)
app.register_blueprint(reviews.bp)
app.register_blueprint(group_expenses.bp)
app.register_blueprint(interests.bp)
app.register_blueprint(assistant.bp)
app.register_blueprint(admin.bp)
app.register_blueprint(notifications.bp)
app.register_blueprint(destination_interests.bp)

@app.get("/api/health")
def health():
    try:
        check_database_connection()

        return jsonify({
            "status": "ok",
            "database": "connected",
        }), 200

    except Exception:
        app.logger.exception("Database health check failed")

        return jsonify({
            "status": "error",
            "database": "disconnected",
        }), 503


@app.errorhandler(404)
def not_found(_error):
    return jsonify({"error": "Not found"}), 404


@app.errorhandler(500)
def server_error(_error):
    app.logger.exception("Unhandled server error")

    return jsonify({"error": "Server error"}), 500


def initialize_database():
    """Verify MongoDB and ensure indexes exist."""
    check_database_connection()
    create_database_indexes()
    ensure_cache_index()
    ensure_review_indexes()
    ensure_group_indexes()
    ensure_notification_indexes()


if __name__ == "__main__":
    initialize_database()

    if os.getenv("PRELOAD_MODEL", "1") == "1":
        get_recommender()

    app.run(
        host="0.0.0.0",
        port=5000,
        debug=os.getenv("FLASK_DEBUG", "0") == "1",
        use_reloader=False,
    )
