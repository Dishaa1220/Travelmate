import os
import re
import json
from collections import defaultdict
from difflib import get_close_matches

import pandas as pd
from dotenv import load_dotenv
from pymongo import MongoClient

REVIEWS_FILE = "data/Review_db.csv"
PLACES_FILE = "data/Top Indian Places to Visit.csv"
OUTPUT_CSV = "data/places_clean.csv"

MAX_REVIEWS_PER_PLACE = 40   # reviews joined into one text per place
MAX_TEXT_CHARS = 6000        # keeps documents small for the free Atlas tier
MIN_REVIEWS = 5              # review-only places need at least this many reviews


def norm(text):
    """Lowercase and strip punctuation so names can be matched."""
    return re.sub(r"[^a-z0-9]+", " ", str(text).lower()).strip()


# ---------- 1. Top Indian Places (325 rows) ----------
top = pd.read_csv(PLACES_FILE)
top = top.drop(columns=["Unnamed: 0"], errors="ignore")
top = top.apply(lambda c: c.str.strip() if c.dtype == "object" else c)
top = top.drop_duplicates(subset=["City", "Name"]).reset_index(drop=True)

for col in ["Google review rating", "Entrance Fee in INR",
            "time needed to visit in hrs", "Number of google review in lakhs"]:
    top[col] = pd.to_numeric(top[col], errors="coerce")

top["city_key"] = top["City"].map(norm)
top["name_key"] = top["Name"].map(norm)
print("Top places loaded:", len(top))

# ---------- 2. Reviews (1.48 million rows) -> one row per place ----------
reviews = pd.read_csv(REVIEWS_FILE, usecols=["City", "Place", "Review", "Rating"])
reviews["Rating"] = pd.to_numeric(reviews["Rating"], errors="coerce")
reviews = reviews.dropna(subset=["City", "Place", "Review"])
reviews["City"] = reviews["City"].astype(str).str.strip()
reviews["Place"] = reviews["Place"].astype(str).str.strip()
reviews["Review"] = reviews["Review"].astype(str)
print("Reviews loaded:", len(reviews))


def combine(texts):
    return " ".join(list(texts)[:MAX_REVIEWS_PER_PLACE])[:MAX_TEXT_CHARS]


agg = (
    reviews.groupby(["City", "Place"])
    .agg(avg_rating=("Rating", "mean"),
         review_count=("Review", "size"),
         review_text=("Review", combine))
    .reset_index()
)
agg["city_key"] = agg["City"].map(norm)
agg["name_key"] = agg["Place"].map(norm)
print("Unique places in reviews:", len(agg))

# ---------- 3. Match the two datasets (same city + same/similar name) ----------
review_index = dict(zip(zip(agg.city_key, agg.name_key), agg.index))
names_by_city = defaultdict(list)
for ck, nk in zip(agg.city_key, agg.name_key):
    names_by_city[ck].append(nk)

matched = {}
for i, row in top.iterrows():
    key = (row.city_key, row.name_key)
    if key in review_index:
        matched[i] = review_index[key]
        continue
    close = get_close_matches(row.name_key, names_by_city.get(row.city_key, []),
                              n=1, cutoff=0.8)
    if close:
        matched[i] = review_index[(row.city_key, close[0])]

print("Top places matched with reviews:", len(matched), "of", len(top))

# ---------- 4. Build the final places records ----------
records = []
used = set(matched.values())

for i, row in top.iterrows():
    r = agg.loc[matched[i]] if i in matched else None
    rating = row["Google review rating"]
    if pd.isna(rating) and r is not None:
        rating = r.avg_rating
    lakhs = row["Number of google review in lakhs"]

    records.append({
        "name": row["Name"],
        "city": row["City"],
        "state": row["State"],
        "zone": row["Zone"],
        "category": row["Type"],
        "significance": row["Significance"],
        "description": (f"{row['Name']} is a {row['Type']} in {row['City']}, "
                        f"{row['State']}. Significance: {row['Significance']}. "
                        f"Best time to visit: {row['Best Time to visit']}."),
        "rating": None if pd.isna(rating) else round(float(rating), 1),
        "review_count": int(r.review_count) if r is not None else 0,
        "google_review_count": None if pd.isna(lakhs) else int(lakhs * 100000),
        "review_text": r.review_text if r is not None else "",
        "establishment_year": str(row["Establishment Year"]),
        "time_needed_hrs": row["time needed to visit in hrs"],
        "entrance_fee_inr": row["Entrance Fee in INR"],
        "best_time_to_visit": row["Best Time to visit"],
        "weekly_off": row["Weekly Off"] if pd.notna(row["Weekly Off"]) else "None",
        "dslr_allowed": row["DSLR Allowed"] == "Yes",
        "airport_within_50km": row["Airport with 50km Radius"] == "Yes",
        "source": "both" if r is not None else "top_places",
    })

# Places that only appear in the reviews file
city_state = dict(zip(top.city_key, top.State))
review_only = 0
for j, r in agg.iterrows():
    if j in used or r.review_count < MIN_REVIEWS:
        continue
    review_only += 1
    records.append({
        "name": r.Place,
        "city": r.City,
        "state": city_state.get(r.city_key),
        "zone": None,
        "category": "General",
        "significance": None,
        "description": f"{r.Place} is a place to visit in {r.City}.",
        "rating": None if pd.isna(r.avg_rating) else round(float(r.avg_rating), 1),
        "review_count": int(r.review_count),
        "google_review_count": None,
        "review_text": r.review_text,
        "establishment_year": None,
        "time_needed_hrs": None,
        "entrance_fee_inr": None,
        "best_time_to_visit": None,
        "weekly_off": None,
        "dslr_allowed": None,
        "airport_within_50km": None,
        "source": "reviews",
    })

print("Review-only places added:", review_only)

df = pd.DataFrame(records)
df.to_csv(OUTPUT_CSV, index=False)
print("Final places:", len(df), "| saved to", OUTPUT_CSV)

# ---------- 5. Upload to Atlas ----------
docs = json.loads(df.to_json(orient="records"))   # converts NaN to null

load_dotenv()
client = MongoClient(os.getenv("MONGO_URI"))
places = client["travelmate"]["places"]

places.delete_many({})                            # safe to re-run
for start in range(0, len(docs), 1000):
    places.insert_many(docs[start:start + 1000])

print("Uploaded to Atlas:", places.count_documents({}), "places")