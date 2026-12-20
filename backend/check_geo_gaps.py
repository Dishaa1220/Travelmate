"""
check_geo_gaps.py  -  why do some places have no coordinates?

Run from the backend folder:   python check_geo_gaps.py
Read-only: it changes nothing and prints no secrets.
"""
import json
from collections import Counter

from dotenv import load_dotenv

load_dotenv()

from extensions import db  # noqa: E402
import geo_utils  # noqa: E402

with open(geo_utils._PATH, encoding="utf-8") as f:
    raw = json.load(f)

known_keys = {geo_utils._norm(k) for k in raw}

ok = no_city = not_in_cache = empty_entry = 0
unmatched = Counter()

for place in db.places.find({}, {"city": 1}):
    city = place.get("city")
    if not city or not str(city).strip():
        no_city += 1
    elif geo_utils._norm(city) not in known_keys:
        not_in_cache += 1
        unmatched[city] += 1
    elif geo_utils.city_coords(city) is None:
        empty_entry += 1
        unmatched[city] += 1
    else:
        ok += 1

total = ok + no_city + not_in_cache + empty_entry
print(f"Places checked:                      {total}")
print(f"  have city coordinates:             {ok}")
print(f"  place has no city value:           {no_city}")
print(f"  city name not in the cache file:   {not_in_cache}")
print(f"  city in cache but entry is empty:  {empty_entry}")
print()
print(f"Cache file: {len(raw)} cities, {len(geo_utils._load())} with usable coordinates")
print()
print("Most common cities still missing coordinates:")
for city, n in unmatched.most_common(20):
    print(f"  {n:5d}  {city}")
print()
print(f"Distinct cities missing: {len(unmatched)}")