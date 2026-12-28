import random

import requests

BASE = "http://127.0.0.1:5000/api"

email = f"interests{random.randint(10000, 99999)}@example.com"
r = requests.post(f"{BASE}/auth/register",
                  json={"name": "Interest Test", "email": email, "password": "secret123"})
H = {"Authorization": f"Bearer {r.json()['token']}"}

for destination in ["Ayodhya", "Goa", "Jaipur", "Varanasi", "Kerala", "Nowhereland"]:
    r = requests.get(f"{BASE}/destination-interests", headers=H,
                     params={"destination": destination})
    d = r.json()
    if not d.get("found"):
        print(f"{destination}: not found ({d.get('message')})\n")
        continue
    offered = ", ".join(f"{i['label']} ({i['places']})" for i in d["interests"])
    print(f"{d['destination']}: {d['total_places']} places")
    print(f"  interests: {offered or 'none'}\n")

r = requests.get(f"{BASE}/destination-interests", params={"destination": "Goa"})
print("No token:", r.status_code, "(should be 401)")