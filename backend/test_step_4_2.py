
import time
import requests

from app import app
from extensions import db


BASE_URL = "http://127.0.0.1:5000/api"


def run_test():
    print("TRAVELMATE STEP 4.2 TEST")
    print("=" * 40)

    # Get two real place IDs from the existing places collection.
    places = list(db.places.find({}, {"_id": 1}).limit(2))

    if len(places) < 2:
        raise RuntimeError(
            "At least two places must exist in MongoDB to run this test."
        )

    place_id_1 = str(places[0]["_id"])
    place_id_2 = str(places[1]["_id"])

    email = f"step42_{time.time_ns()}@example.com"

    # Register a temporary test user.
    register_response = requests.post(
        f"{BASE_URL}/auth/register",
        json={
            "name": "Step 4.2 Test",
            "email": email,
            "password": "TestPassword123!",
        },
        timeout=15,
    )

    assert register_response.status_code in (200, 201), (
        f"Registration failed: {register_response.text}"
    )

    token = register_response.json()["token"]

    headers = {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json",
    }

    # Create a test trip.
    trip_response = requests.post(
        f"{BASE_URL}/trips",
        headers=headers,
        json={"trip_name": "Step 4.2 Reorder Test"},
        timeout=15,
    )

    assert trip_response.status_code == 201, trip_response.text

    trip_id = trip_response.json()["id"]

    # Add two destinations to Day 1.
    for place_id in (place_id_1, place_id_2):
        response = requests.post(
            f"{BASE_URL}/trips/{trip_id}/places",
            headers=headers,
            json={
                "place_id": place_id,
                "day_number": 1,
            },
            timeout=15,
        )

        assert response.status_code == 201, response.text

    # Read the trip to obtain the trip-place IDs.
    detail_response = requests.get(
        f"{BASE_URL}/trips/{trip_id}",
        headers=headers,
        timeout=15,
    )

    assert detail_response.status_code == 200, detail_response.text

    day_places = detail_response.json()["days"][0]["places"]

    assert len(day_places) == 2, (
        f"Expected 2 destinations, got {len(day_places)}"
    )

    first_id = day_places[0]["id"]
    second_id = day_places[1]["id"]

    # Reverse their order.
    reorder_response = requests.put(
        f"{BASE_URL}/trips/{trip_id}/places/reorder",
        headers=headers,
        json={
            "day_number": 1,
            "place_ids": [second_id, first_id],
        },
        timeout=15,
    )

    assert reorder_response.status_code == 200, reorder_response.text

    # Confirm the new order was saved in MongoDB and returned by the API.
    verify_response = requests.get(
        f"{BASE_URL}/trips/{trip_id}",
        headers=headers,
        timeout=15,
    )

    assert verify_response.status_code == 200, verify_response.text

    saved_places = verify_response.json()["days"][0]["places"]
    saved_ids = [place["id"] for place in saved_places]

    assert saved_ids == [second_id, first_id], (
        f"Incorrect saved order: {saved_ids}"
    )

    # Duplicate IDs must be rejected.
    invalid_response = requests.put(
        f"{BASE_URL}/trips/{trip_id}/places/reorder",
        headers=headers,
        json={
            "day_number": 1,
            "place_ids": [first_id, first_id],
        },
        timeout=15,
    )

    assert invalid_response.status_code == 400, (
        f"Expected 400 for duplicate IDs, got "
        f"{invalid_response.status_code}: {invalid_response.text}"
    )

    # An incomplete list must also be rejected.
    incomplete_response = requests.put(
        f"{BASE_URL}/trips/{trip_id}/places/reorder",
        headers=headers,
        json={
            "day_number": 1,
            "place_ids": [first_id],
        },
        timeout=15,
    )

    assert incomplete_response.status_code == 400, (
        f"Expected 400 for incomplete list, got "
        f"{incomplete_response.status_code}: "
        f"{incomplete_response.text}"
    )

    print("PASS: Temporary user registered.")
    print("PASS: Test trip created.")
    print("PASS: Two destinations added.")
    print("PASS: Destination order changed.")
    print("PASS: New order persisted and returned by API.")
    print("PASS: Duplicate IDs rejected.")
    print("PASS: Incomplete destination list rejected.")
    print()
    print("ALL STEP 4.2 TESTS PASSED!")


if __name__ == "__main__":
    with app.app_context():
        run_test()
