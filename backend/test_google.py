
import os
import requests
from dotenv import load_dotenv

load_dotenv()

API_KEY = os.getenv("GOOGLE_MAPS_API_KEY")

url = "https://places.googleapis.com/v1/places:searchText"

headers = {
    "Content-Type": "application/json",
    "X-Goog-Api-Key": API_KEY,
    "X-Goog-FieldMask": (
        "places.displayName,"
        "places.formattedAddress,"
        "places.location,"
        "places.rating,"
        "places.types"
    )
}

data = {
    "textQuery": "Tourist attractions in Jaipur"
}

response = requests.post(
    url,
    headers=headers,
    json=data
)

print("Status:", response.status_code)
print(response.json())
