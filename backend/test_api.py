import random
import requests

BASE = "http://127.0.0.1:5000/api"
email = f"test{random.randint(1000, 9999)}@example.com"

r = requests.post(f"{BASE}/auth/register",
                  json={"name": "Test", "email": email, "password": "secret123"})
print("register:", r.status_code)
H = {"Authorization": f"Bearer {r.json()['token']}"}

r = requests.get(f"{BASE}/recommend", params={"q": "peaceful beach"}, headers=H)
places = r.json()
print("recommend:", r.status_code, [p["name"] for p in places])

r = requests.post(f"{BASE}/trips", headers=H,
                  json={"trip_name": "Goa test", "start_date": "2027-01-10",
                        "end_date": "2027-01-14"})
trip_id = r.json()["id"]
print("create trip:", r.status_code)

r = requests.post(f"{BASE}/trips/{trip_id}/places", headers=H,
                  json={"place_id": places[0]["_id"], "day_number": 1})
print("add place:", r.status_code, r.json())

r = requests.get(f"{BASE}/trips/{trip_id}", headers=H)
print("trip detail:", r.status_code, r.json())

r = requests.get(f"{BASE}/trips")          # no token on purpose
print("no token:", r.status_code, "(should be 401)")