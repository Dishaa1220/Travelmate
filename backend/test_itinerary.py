import random
import requests

BASE = "http://127.0.0.1:5000/api"
email = f"test{random.randint(1000, 9999)}@example.com"

r = requests.post(f"{BASE}/auth/register",
                  json={"name": "Test", "email": email, "password": "secret123"})
H = {"Authorization": f"Bearer {r.json()['token']}"}

r = requests.get(f"{BASE}/destinations", params={"q": "goa"}, headers=H)
print("destinations:", r.status_code, r.json())

r = requests.post(f"{BASE}/itinerary/generate", headers=H, json={
    "destination": "Goa", "days": 3, "people": 4,
    "interests": ["beach", "spiritual", "food"],
    "pace": "moderate", "budget_total": 2000,
})
print("generate:", r.status_code)
if r.status_code != 200:
    print(r.text[:500])
    raise SystemExit

res = r.json()
for d in res.get("days", []):
    print(f"\nDay {d['day']} - {d['city']} - {d['hours']} h - Rs {d['cost_group']}")
    for p in d["places"]:
        print("  ", p["name"], "|", p["category"], "|", p["matched"],
              "|", p["hours"], "h", "(est.)" if p["hours_estimated"] else "")
print("\nSummary:", res.get("summary"))
print("Notes:", res.get("notes"))

r = requests.post(f"{BASE}/itinerary/save", headers=H, json={
    "trip_name": "Goa test", "destination": "Goa", "people": 4,
    "days": [{"places": [{"place_id": p["place_id"]} for p in d["places"]]}
             for d in res["days"]],
})
print("\nsave:", r.status_code, r.json())