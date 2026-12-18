import os
import re
from dotenv import load_dotenv
from pymongo import MongoClient, UpdateOne

RULES = [
    ("Wildlife Sanctuary", ["wildlife", "sanctuary", "national park", "tiger reserve", "zoo"]),
    ("Beach", ["beach"]),
    ("Hill Station", ["hill station", "hills", "hill"]),
    ("Waterfall", ["waterfall", "waterfalls", "falls"]),
    ("Fort", ["fort"]),
    ("Palace", ["palace", "mahal"]),
    ("Temple", ["temple", "mandir"]),
    ("Religious Site", ["church", "mosque", "masjid", "dargah", "gurudwara",
                        "gurdwara", "monastery", "ashram", "cathedral"]),
    ("Lake", ["lake", "dam", "backwater", "backwaters"]),
    ("Museum", ["museum", "gallery"]),
    ("Park/Garden", ["park", "garden", "gardens"]),
    ("Cave", ["cave", "caves"]),
    ("Shopping", ["mall", "market", "bazaar"]),
]

def guess_category(name):
    name = name.lower()
    for category, words in RULES:
        for w in words:
            if re.search(r"\b" + re.escape(w) + r"\b", name):
                return category
    return None

load_dotenv()
places = MongoClient(os.getenv("MONGO_URI"))["travelmate"]["places"]

print("General before:", places.count_documents({"category": "General"}))

ops = []
for doc in places.find({"category": "General"}, {"name": 1}):
    cat = guess_category(doc["name"])
    if cat:
        ops.append(UpdateOne({"_id": doc["_id"]}, {"$set": {"category": cat}}))

if ops:
    places.bulk_write(ops)

print("Updated:", len(ops))
print("General after:", places.count_documents({"category": "General"}))