
import os
import requests
from dotenv import load_dotenv

load_dotenv()

API_KEY = os.getenv("GOOGLE_MAPS_API_KEY")

PLACES_URL = "https://places.googleapis.com/v1/places:searchText"


def search_places(query):

    headers = {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": API_KEY,
        "X-Goog-FieldMask": (
            "places.id,"
            "places.displayName,"
            "places.formattedAddress,"
            "places.location,"
            "places.rating,"
            "places.types,"
            "places.priceLevel"
        )
    }

    data = {
        "textQuery": query,
        "maxResultCount": 10
    }

    response = requests.post(
        PLACES_URL,
        headers=headers,
        json=data,
        timeout=20
    )

    response.raise_for_status()

    return response.json().get("places", [])
