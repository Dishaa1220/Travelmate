import os

import pandas as pd
from dotenv import load_dotenv
from pymongo import MongoClient
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.metrics.pairwise import linear_kernel

TEXT_WEIGHT = 0.85     # how much the text match counts
RATING_WEIGHT = 0.15   # how much the rating counts

FIELDS = {
    "name": 1, "city": 1, "state": 1, "category": 1, "significance": 1,
    "description": 1, "rating": 1, "review_count": 1, "review_text": 1,
    "entrance_fee_inr": 1, "best_time_to_visit": 1, "time_needed_hrs": 1,
    "google_review_count": 1,
}

# Columns used when ranking (keeps the copy small and fast)
LIGHT_COLS = ["_id", "name", "city", "state", "category", "rating",
              "entrance_fee_inr", "best_time_to_visit", "time_needed_hrs",
              "rating_norm"]

# Columns returned to the caller
OUT_COLS = ["_id", "name", "city", "state", "category", "rating",
            "entrance_fee_inr", "best_time_to_visit", "time_needed_hrs",
            "similarity", "score"]


def _to_records(d):
    out = d[OUT_COLS].astype(object).where(d[OUT_COLS].notna(), None)
    return out.to_dict("records")


class Recommender:
    def __init__(self):
        load_dotenv()
        db = MongoClient(os.getenv("MONGO_URI"))["travelmate"]
        df = pd.DataFrame(list(db.places.find({}, FIELDS)))
        df["_id"] = df["_id"].astype(str)
        if "google_review_count" not in df.columns:
            df["google_review_count"] = float("nan")

        text_cols = ["name", "city", "state", "category", "significance",
                     "description", "review_text"]
        for c in text_cols:
            df[c] = df[c].fillna("").astype(str)

        # One text per place. Important fields are repeated so they weigh more.
        df["combined"] = (
            (df["name"] + " ") * 3
            + (df["city"] + " ") * 2
            + (df["state"] + " ")
            + (df["category"] + " ") * 3
            + (df["significance"] + " ") * 2
            + df["description"] + " "
            + df["review_text"]
        )

        # Weighted rating: places with few reviews are pulled towards the average
        n = pd.to_numeric(df["google_review_count"], errors="coerce")
        n = n.fillna(df["review_count"]).fillna(0)
        C = df["rating"].mean()
        m = 30
        R = df["rating"].fillna(C)
        df["rating_norm"] = ((n / (n + m)) * R + (m / (n + m)) * C) / 5.0

        self.df = df.reset_index(drop=True)
        self.vectorizer = TfidfVectorizer(
            stop_words="english", ngram_range=(1, 2),
            min_df=2, max_features=60000, sublinear_tf=True,
        )
        self.matrix = self.vectorizer.fit_transform(self.df["combined"])
        print(f"Recommender ready: {len(self.df)} places, "
              f"{self.matrix.shape[1]} terms")

    def recommend(self, query, top_n=5, city=None, category=None,
                  min_rating=None, region=None):
        q_vec = self.vectorizer.transform([query])
        sim = linear_kernel(q_vec, self.matrix).ravel()      # cosine similarity

        d = self.df[LIGHT_COLS].copy()
        d["similarity"] = sim
        d["score"] = TEXT_WEIGHT * d["similarity"] + RATING_WEIGHT * d["rating_norm"]

        d = d[d["similarity"] > 0]                           # must match the query
        if city:
            d = d[d["city"].str.lower() == city.lower()]
        if region:                                           # city OR state
            r = region.strip().lower()
            d = d[(d["city"].str.lower() == r) | (d["state"].str.lower() == r)]
        if category:
            d = d[d["category"].str.lower().str.contains(category.lower(), na=False)]
        if min_rating:
            d = d[d["rating"].fillna(0) >= min_rating]

        d = d.sort_values("score", ascending=False).head(top_n)
        return _to_records(d)

    def destinations(self, q="", limit=10):
        """Cities and states that exist in the data, for the autocomplete."""
        q = q.strip().lower()
        found = []
        for kind in ("state", "city"):
            counts = self.df[self.df[kind] != ""][kind].value_counts()
            for name, n in counts.items():
                if not q or q in name.lower():
                    found.append({"name": name, "type": kind, "places": int(n)})
        found.sort(key=lambda x: (not x["name"].lower().startswith(q),
                                  -x["places"]))
        return found[:limit]

    def top_rated(self, region=None, top_n=60):
        """Best-rated places, no text match needed. Used to fill empty days."""
        d = self.df[LIGHT_COLS].copy()
        d["similarity"] = 0.0
        d["score"] = d["rating_norm"]
        if region:
            r = region.strip().lower()
            d = d[(d["city"].str.lower() == r) | (d["state"].str.lower() == r)]
        d = d.sort_values("score", ascending=False).head(top_n)
        return _to_records(d)


if __name__ == "__main__":
    rec = Recommender()
    tests = [
        ("peaceful beach with good food", {}),
        ("historical fort and palace", {"city": "Jaipur"}),
        ("temple spiritual religious", {"min_rating": 4.5}),
        ("hill station cool weather", {}),
    ]
    for query, options in tests:
        print("\nQUERY:", query, options)
        for r in rec.recommend(query, **options):
            print(f"  {r['name']} ({r['city']}) | {r['category']} | "
                  f"rating {r['rating']} | score {r['score']:.3f}")