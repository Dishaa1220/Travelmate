from google_services.places_service import search_places

results = search_places("Tourist attractions in Jaipur")

for place in results:
    print("----------------------")
    print("Name:", place.get("displayName", {}).get("text"))
    print("Address:", place.get("formattedAddress"))
    print("Rating:", place.get("rating"))