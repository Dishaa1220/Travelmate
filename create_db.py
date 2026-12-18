import os
from dotenv import load_dotenv
from pymongo import MongoClient, ASCENDING

# Load the connection string from .env
load_dotenv()
client = MongoClient(os.getenv("MONGO_URI"))

# Test the connection first
client.admin.command("ping")
print("Connected to Atlas successfully")

db = client["travelmate"]

collections = [
    "users", "places", "trips", "trip_places",
    "groups", "group_members", "expenses", "expense_splits",
]

existing = db.list_collection_names()
for name in collections:
    if name not in existing:
        db.create_collection(name)
        print("Created:", name)
    else:
        print("Already exists:", name)

# Indexes (speed up searches and enforce rules)
db.users.create_index("email", unique=True)  # no duplicate emails
db.places.create_index([("city", ASCENDING)])
db.places.create_index([("category", ASCENDING)])
db.trips.create_index("user_id")
db.trip_places.create_index([("trip_id", 1), ("day_number", 1), ("visit_order", 1)])
db.groups.create_index("trip_id")
db.group_members.create_index("group_id")
db.expenses.create_index("group_id")
db.expense_splits.create_index("expense_id")

print("Database ready:", db.list_collection_names())