from extensions import db

NO_STATE = {"$or": [{"state": None}, {"state": ""}]}

total = db.places.count_documents({})
no_state = db.places.count_documents(NO_STATE)
print(f"Places: {total} | without a state: {no_state}")

print("\nCities with the most places but no state:")
rows = db.places.aggregate([
    {"$match": NO_STATE},
    {"$group": {"_id": "$city", "n": {"$sum": 1}}},
    {"$sort": {"n": -1}},
    {"$limit": 20},
])
for r in rows:
    print(f"  {r['_id']}: {r['n']}")

print("\nPlaces in Goa-area cities:")
query = {"city": {"$regex": "goa|panaji|margao|calangute|candolim|baga", "$options": "i"}}
for p in db.places.find(query, {"name": 1, "city": 1, "state": 1, "category": 1}).limit(40):
    print(" ", p["name"], "|", p["city"], "|", p.get("state"), "|", p.get("category"))