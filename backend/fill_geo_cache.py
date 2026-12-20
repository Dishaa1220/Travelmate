"""
fill_geo_cache.py  -  fill missing cities in city_geo_cache.json

Run from the backend folder:
    python fill_geo_cache.py --limit 5     (small test first)
    python fill_geo_cache.py               (everything missing, about 5-6 minutes)

What it does
  1. Finds every city used by your places that has no usable coordinates.
  2. Uses built-in coordinates for the biggest Indian cities (no internet needed).
  3. Looks up the rest on OpenStreetMap (Nominatim), 1 request per second.
  4. Saves progress as it goes. Safe to stop with Ctrl+C and run again.

A backup is saved once as city_geo_cache.backup.json. Nothing is sent but city names.
"""
import argparse
import json
import os
import shutil
import time
from collections import Counter

import requests
from dotenv import load_dotenv

load_dotenv()

from extensions import db  # noqa: E402
import geo_utils  # noqa: E402

CACHE_PATH = geo_utils._PATH
BACKUP_PATH = CACHE_PATH.replace(".json", ".backup.json")

NOMINATIM = "https://nominatim.openstreetmap.org/search"
HEADERS = {"User-Agent": "TravelmateCollegeProject/1.0"}
DELAY_SECONDS = 1.1  # Nominatim allows at most 1 request per second
MAX_CONSECUTIVE_ERRORS = 5

# Roughly the box around India, to reject wrong matches in other countries
LAT_RANGE = (6.0, 37.5)
LON_RANGE = (68.0, 98.0)

# Well-known cities: (state, lat, lon)
SEED = {
    "new delhi": ("Delhi", 28.6139, 77.2090),
    "mumbai": ("Maharashtra", 19.0760, 72.8777),
    "bengaluru": ("Karnataka", 12.9716, 77.5946),
    "pune": ("Maharashtra", 18.5204, 73.8567),
    "chennai": ("Tamil Nadu", 13.0827, 80.2707),
    "hyderabad": ("Telangana", 17.3850, 78.4867),
    "kolkata": ("West Bengal", 22.5726, 88.3639),
    "jaipur": ("Rajasthan", 26.9124, 75.7873),
    "ahmedabad": ("Gujarat", 23.0225, 72.5714),
    "nashik": ("Maharashtra", 19.9975, 73.7898),
    "nagpur": ("Maharashtra", 21.1458, 79.0882),
    "udaipur": ("Rajasthan", 24.5854, 73.7125),
    "varanasi": ("Uttar Pradesh", 25.3176, 82.9739),
    "lucknow": ("Uttar Pradesh", 26.8467, 80.9462),
    "coimbatore": ("Tamil Nadu", 11.0168, 76.9558),
    "leh": ("Ladakh", 34.1526, 77.5771),
    "vadodara": ("Gujarat", 22.3072, 73.1812),
    "bhubaneswar": ("Odisha", 20.2961, 85.8245),
    "darjeeling": ("West Bengal", 27.0410, 88.2663),
    "bhopal": ("Madhya Pradesh", 23.2599, 77.4126),
}


def in_india(lat, lon):
    return LAT_RANGE[0] <= lat <= LAT_RANGE[1] and LON_RANGE[0] <= lon <= LON_RANGE[1]


def load_cache():
    try:
        with open(CACHE_PATH, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_cache(cache):
    tmp = CACHE_PATH + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(cache, f, indent=1, ensure_ascii=False)
    os.replace(tmp, CACHE_PATH)  # never leaves a half-written file


def cities_to_fill():
    """{city name: most common state} for cities without usable coordinates."""
    states = {}
    for p in db.places.find({}, {"city": 1, "state": 1}):
        city = p.get("city")
        if not city or not str(city).strip():
            continue
        if geo_utils.city_coords(city) is None:
            states.setdefault(city, Counter())[p.get("state") or ""] += 1
    return {c: cnt.most_common(1)[0][0] for c, cnt in states.items()}


def lookup(session, city, state):
    """One Nominatim lookup. Returns (lat, lon) or None. Raises on network errors."""
    queries = []
    if state:
        queries.append(f"{city}, {state}, India")
    queries.append(f"{city}, India")
    for q in queries:
        r = session.get(
            NOMINATIM,
            params={"q": q, "format": "json", "limit": 1, "countrycodes": "in"},
            headers=HEADERS,
            timeout=15,
        )
        r.raise_for_status()
        time.sleep(DELAY_SECONDS)
        data = r.json()
        if data:
            lat, lon = float(data[0]["lat"]), float(data[0]["lon"])
            if in_india(lat, lon):
                return lat, lon
    return None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--limit", type=int, default=0, help="only handle this many cities (test run)")
    args = parser.parse_args()

    cache = load_cache()
    if not os.path.exists(BACKUP_PATH) and os.path.exists(CACHE_PATH):
        shutil.copyfile(CACHE_PATH, BACKUP_PATH)
        print(f"Backup saved: {BACKUP_PATH}")

    todo = cities_to_fill()
    print(f"Cities missing coordinates: {len(todo)}")
    if args.limit:
        todo = dict(list(todo.items())[: args.limit])
        print(f"Test run: handling only {len(todo)}")

    session = requests.Session()
    added = failed = errors_in_a_row = 0

    try:
        for n, (city, state) in enumerate(sorted(todo.items()), start=1):
            seed = SEED.get(geo_utils._norm(city))
            if seed:
                cache[city] = {"state": seed[0], "lat": seed[1], "lon": seed[2]}
                added += 1
                print(f"[{n}/{len(todo)}] {city}: built-in")
                continue

            try:
                found = lookup(session, city, state)
                errors_in_a_row = 0
            except (requests.RequestException, ValueError, KeyError) as e:
                errors_in_a_row += 1
                print(f"[{n}/{len(todo)}] {city}: network problem ({type(e).__name__})")
                if errors_in_a_row >= MAX_CONSECUTIVE_ERRORS:
                    print("Too many network errors. Check your internet or DNS "
                          "(try a mobile hotspot), then run this again.")
                    break
                continue

            if found:
                cache[city] = {"state": state, "lat": found[0], "lon": found[1]}
                added += 1
                print(f"[{n}/{len(todo)}] {city}: {found[0]:.4f}, {found[1]:.4f}")
            else:
                failed += 1
                print(f"[{n}/{len(todo)}] {city}: not found")

            if added and added % 10 == 0:
                save_cache(cache)
    except KeyboardInterrupt:
        print("\nStopped by you. Saving what was found so far...")

    save_cache(cache)
    print(f"\nDone. Added {added}, not found {failed}. Cache now has {len(cache)} cities.")
    print("Run  python check_geo_gaps.py  to see the new coverage.")


if __name__ == "__main__":
    main()