import re
from collections import defaultdict
import math

INTEREST_QUERIES = {
    "beach": "beach sea sand sunset swimming",
    "spiritual": "temple religious spiritual pilgrimage worship",
    "historical": "historical fort palace heritage monument ancient",
    "nature": "nature scenic hills waterfall lake forest",
    "wildlife": "wildlife safari sanctuary national park animals",
    "adventure": "adventure trekking rafting camping water sports",
    "food": "food street food restaurants local cuisine",
    "shopping": "shopping market bazaar mall",
    "culture": "museum art culture gallery heritage",
    "relaxation": "peaceful calm relaxing quiet serene",
}
POPULAR_QUERY = "popular famous tourist attraction sightseeing"

LABELS = {"notes": "Your request", "popular": "Popular pick",
          "budget": "Cheaper alternative"}

# Used when the dataset has no visiting time for a place
DEFAULT_HOURS = {
    "Beach": 2.5, "Temple": 1.5, "Fort": 2.5, "Palace": 2.0, "Museum": 2.0,
    "Hill Station": 3.0, "Waterfall": 2.0, "Lake": 2.0, "Park/Garden": 1.5,
    "Wildlife Sanctuary": 3.5, "Religious Site": 1.5, "Shopping": 2.0,
    "Cave": 2.0,
}
FALLBACK_HOURS = 2.0
MAX_VISIT_HOURS = 8.0

PACE = {
    "relaxed": {"hours": 4.0, "max_places": 2},
    "moderate": {"hours": 6.0, "max_places": 3},
    "packed": {"hours": 8.0, "max_places": 4},
}
SLOT_ORDER = {"morning": 0, "afternoon": 1, "evening": 2, "night": 3}


# ---------------- helpers ----------------

def _norm(s):
    return re.sub(r"[^a-z0-9]+", " ", str(s).lower()).strip()


def _num(v):
    """A float, or None when the value is missing or NaN."""
    try:
        f = float(v)
    except (TypeError, ValueError):
        return None
    return None if math.isnan(f) else f


def _txt(v):
    """A string, or None when the value is missing."""
    return v if isinstance(v, str) and v.strip() else None


def _fee(p):
    return _num(p.get("entrance_fee_inr")) or 0


def _score(p):
    return _num(p.get("score")) or 0


def _hours(p):
    """(hours, is_estimate)"""
    h = _num(p.get("time_needed_hrs"))
    if h is not None and h > 0:
        return min(h, MAX_VISIT_HOURS), False
    return DEFAULT_HOURS.get(p.get("category"), FALLBACK_HOURS), True

def _slot(p):
    return SLOT_ORDER.get(str(p.get("best_time_to_visit") or "").strip().lower(), 1)


def _same_place(a, b):
    """Probably the same attraction, e.g. 'Amber Fort' and 'Amber Fort Palace'."""
    if a.get("city") != b.get("city"):
        return False
    x, y = _norm(a["name"]), _norm(b["name"])
    if x == y:
        return True
    ta, tb = set(x.split()), set(y.split())
    small, big = (ta, tb) if len(ta) <= len(tb) else (tb, ta)
    return len(small) >= 2 and small <= big


def _place_out(p, people):
    hours, estimated = _hours(p)
    fee = _num(p.get("entrance_fee_inr"))
    return {
        "place_id": p["_id"],
        "name": p["name"],
        "city": _txt(p.get("city")),
        "state": _txt(p.get("state")),
        "category": _txt(p.get("category")),
        "rating": _num(p.get("rating")),
        "fee_per_person": fee,
        "fee_group": None if fee is None else fee * people,
        "hours": hours,
        "hours_estimated": estimated,
        "best_time": _txt(p.get("best_time_to_visit")),
        "matched": p["matched"],
    }

# ---------------- main function ----------------

def generate_itinerary(rec, destination, days, people, interests, notes="",
                       budget_total=None, pace="moderate"):
    cfg = PACE.get(pace, PACE["moderate"])
    needed = days * cfg["max_places"]

    # 1) One ranked list of places per interest (TF-IDF + cosine similarity)
    queries = [(k, INTEREST_QUERIES[k]) for k in interests if k in INTEREST_QUERIES]
    if notes.strip():
        queries.append(("notes", notes.strip()))
    lists = [(k, rec.recommend(q, top_n=40, region=destination)) for k, q in queries]
    popular = rec.recommend(POPULAR_QUERY, top_n=60, region=destination)
    if not lists:
        lists = [("popular", popular)]

    chosen, seen = [], set()

    def add(place, key):
        if place["_id"] in seen:
            return False
        if any(_same_place(place, c) for c in chosen):
            return False
        item = dict(place)
        item["matched"] = LABELS.get(key, key.title())
        chosen.append(item)
        seen.add(place["_id"])
        return True

    # 2) Take places round-robin so every interest gets a fair share
    pos = [0] * len(lists)
    while len(chosen) < needed:
        progressed = False
        for i, (key, lst) in enumerate(lists):
            while pos[i] < len(lst):
                cand = lst[pos[i]]
                pos[i] += 1
                if add(cand, key):
                    progressed = True
                    break
            if len(chosen) >= needed:
                break
        if not progressed:
            break

   
    # Fill any gaps: keyword-popular places first, then simply the best rated
    for p in popular + rec.top_rated(destination):
        if len(chosen) >= needed:
            break
        add(p, "popular")

    # 3) Budget optimisation: swap the priciest place for a cheaper one
    budget_changed = False
    if budget_total:
        pool = sorted([(k, p) for k, lst in lists + [("popular", popular)] for p in lst],
                      key=lambda kp: -_score(kp[1]))
        guard = 0
        while (chosen and guard < 100
               and sum(_fee(p) for p in chosen) * people > budget_total):
            guard += 1
            priciest = max(chosen, key=_fee)
            if _fee(priciest) == 0:
                break
            chosen.remove(priciest)
            budget_changed = True
            for _, cand in pool:
                if _fee(cand) < _fee(priciest) and add(cand, "budget"):
                    break

    got = {c["matched"] for c in chosen}
    unmet = [k.title() for k, _ in lists
             if k in INTEREST_QUERIES and k.title() not in got]

    # 4) Group by city, then fill days within the hours and places limits
    by_city = defaultdict(list)
    for p in chosen:
        by_city[p["city"]].append(p)
    city_order = sorted(by_city, key=lambda c: -sum(_score(p) for p in by_city[c]))
    ordered = [p for c in city_order
               for p in sorted(by_city[c], key=lambda p: -_score(p))]

    day_lists, cur, cur_hours, dropped = [], [], 0.0, []
    for p in ordered:
        h, _ = _hours(p)
        if cur and (cur[0]["city"] != p["city"]
                    or cur_hours + h > cfg["hours"]
                    or len(cur) >= cfg["max_places"]):
            day_lists.append(cur)
            cur, cur_hours = [], 0.0
        if len(day_lists) >= days:
            dropped.append(p)
            continue
        cur.append(p)
        cur_hours += h
    if cur and len(day_lists) < days:
        day_lists.append(cur)

    # 5) Order each day by the best time to visit
    out_days = []
    for i, day in enumerate(day_lists, start=1):
        day.sort(key=_slot)
        places = [_place_out(p, people) for p in day]
        out_days.append({
            "day": i,
            "city": day[0]["city"],
            "hours": round(sum(pl["hours"] for pl in places), 1),
            "cost_group": round(sum((pl["fee_group"] or 0) for pl in places)),
            "places": places,
        })

    # ---------------- summary and notes ----------------
    all_places = [pl for d in out_days for pl in d["places"]]
    per_person = round(sum((pl["fee_per_person"] or 0) for pl in all_places))
    group_cost = per_person * people
    unknown_fee = sum(1 for pl in all_places if pl["fee_per_person"] is None)

    notes_out = ["Costs shown are entry fees only. Hotels, food and transport "
                 "are not included yet."]
    if any(pl["hours_estimated"] for pl in all_places):
        notes_out.append("Visit times marked (est.) are estimates based on the "
                         "type of place.")
    if unknown_fee:
        notes_out.append(f"{unknown_fee} place(s) have no entry-fee data and are "
                         "counted as ₹0.")
    if len({d["city"] for d in out_days}) > 1:
        notes_out.append("This trip covers several cities. Travel time between "
                         "them is not included yet.")
    if len(out_days) < days:
        notes_out.append(f"Only {len(out_days)} day(s) could be filled with "
                         f"matching places in {destination}.")
    if unmet:
        notes_out.append(f"We found no good matches for {', '.join(unmet)} "
                         f"in {destination} in our data.")
    
    if budget_total:
        if group_cost > budget_total:
            notes_out.append("Even after choosing cheaper places, the entry fees "
                             "are above your budget.")
        elif budget_changed:
            notes_out.append("Some places were swapped for cheaper ones to fit "
                             "your budget.")

    return {
        "destination": destination,
        "days_requested": days,
        "people": people,
        "pace": pace,
        "days": out_days,
        "summary": {
            "total_places": len(all_places),
            "cost_per_person": per_person,
            "cost_group": group_cost,
            "unknown_fee_places": unknown_fee,
            "budget_limit": budget_total,
            "within_budget": (group_cost <= budget_total) if budget_total else None,
        },
        "notes": notes_out,
        "not_scheduled": [p["name"] for p in dropped],
    }