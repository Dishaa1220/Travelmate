import json
import os
import time

import requests

from extensions import db

CONTACT = "dishaabala128@gmailcom"          # <- put your real email here
CACHE_FILE = "city_geo_cache.json"
URL = "https://nominatim.openstreetmap.org/search"
HEADERS = {"User-Agent": f"TravelMate-student-project/1.0 ({CONTACT})"}

NO_STATE = {"$or": [{"state": None}, {"state": ""}]}


def load_cache():
    if os.path.exists(CACHE_FILE):
        with open(CACHE_FILE, encoding="utf-8") as f:
            return json.load(f)
    return {}


def save_cache(cache):
    with open(CACHE_FILE, "w", encoding="utf-8") as f:
        json.dump(cache, f, ensure_ascii=False, indent=1)


def lookup(city):
    """{"state", "lat", "lon"}; {} if not found; None on a network problem."""
    try:
        r = requests.get(URL, headers=HEADERS, timeout=20, params={
            "q": f"{city}, India", "format": "jsonv2", "addressdetails": 1,
            "limit": 1, "countrycodes": "in"})
        r.raise_for_status()
        rows = r.json()
    except Exception as e:
        print("   problem:", e)
        return None
    if not rows:
        return {}
    row = rows[0]
    addr = row.get("address", {})
    state = addr.get("state") or addr.get("state_district") or addr.get("region")
    return {"state": state, "lat": float(row["lat"]), "lon": float(row["lon"])}


cities = sorted(c for c in db.places.distinct("city", NO_STATE) if c)
cache = load_cache()
todo = [c for c in cities if c not in cache]
print(f"Cities without a state: {len(cities)} | still to look up: {len(todo)}")
print(f"Estimated time: about {len(todo) * 1.2 / 60:.0f} minutes. "
      "You can stop with Ctrl+C and run it again later; progress is saved.")

try:
    for i, city in enumerate(todo, start=1):
        result = lookup(city)
        if result is not None:
            cache[city] = result
        if i % 20 == 0:
            save_cache(cache)
            print(f"  {i}/{len(todo)} done")
        time.sleep(1.1)          # Nominatim allows 1 request per second
finally:
    save_cache(cache)

# Write the states into the places collection
known = {s.lower(): s for s in db.places.distinct("state") if s}
updated = 0
for city, info in cache.items():
    if not info or not info.get("state"):
        continue
    state = known.get(info["state"].lower(), info["state"])
    res = db.places.update_many(
        {"city": city, **NO_STATE},
        {"$set": {"state": state, "lat": info["lat"], "lon": info["lon"]}})
    updated += res.modified_count

print("\nPlaces updated:", updated)
print("Places still without a state:", db.places.count_documents(NO_STATE))
not_found = [c for c, v in cache.items() if not v][:20]
if not_found:
    print("Cities not found (first 20):", not_found)