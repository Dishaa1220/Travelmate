import os

from dotenv import load_dotenv
from pymongo import ASCENDING, MongoClient
from recommender import Recommender

load_dotenv()

MONGO_URI = os.getenv("MONGO_URI")

if not MONGO_URI:
    raise RuntimeError("MONGO_URI is missing from the environment.")

client = MongoClient(
    MONGO_URI,
    serverSelectionTimeoutMS=30000,   # was 5000, wait up to 30 seconds
    connectTimeoutMS=20000,
    socketTimeoutMS=20000,
)

import dns.resolver

dns.resolver.default_resolver = dns.resolver.Resolver(configure=False)
dns.resolver.default_resolver.nameservers = ["8.8.8.8", "1.1.1.1"]
dns.resolver.default_resolver.lifetime = 20

db = client["travelmate"]

_rec = None


def check_database_connection():
    """Check whether MongoDB Atlas is reachable."""
    client.admin.command("ping")
    return True


def create_database_indexes():
    """Create indexes used by TravelMate."""
    db.users.create_index(
        [("email", ASCENDING)],
        unique=True,
    )
    db.users.create_index(
        [("firebase_uid", ASCENDING)],
        unique=True,
        partialFilterExpression={"firebase_uid": {"$type": "string"}},
    )

    db.trips.create_index(
        [("user_id", ASCENDING), ("created_at", -1)]
    )

    db.trip_places.create_index(
        [
            ("trip_id", ASCENDING),
            ("day_number", ASCENDING),
            ("visit_order", ASCENDING),
        ]
    )

    db.trip_places.create_index(
        [("trip_id", ASCENDING), ("place_id", ASCENDING)],
        unique=True,
    )


def get_recommender():
    """Build the recommendation model only once."""
    global _rec

    if _rec is None:
        _rec = Recommender()

    return _rec