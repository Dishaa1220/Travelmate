
import uuid

from bson import ObjectId

from app import app
from extensions import db


PASSWORD = "TravelMateStep4@Test123"


def check(condition, message):
    if not condition:
        raise AssertionError(message)
    print(f"PASS: {message}")


def run_test():
    print("\n====================================")
    print(" TRAVELMATE STEP 4 INTEGRATION TEST")
    print("====================================\n")

    places = list(db.places.find({}, {"_id": 1}).limit(2))

    if len(places) < 2:
        raise RuntimeError(
            "At least two places must exist in MongoDB's places collection."
        )

    place_ids = [str(place["_id"]) for place in places]

    owner_email = f"step4_owner_{uuid.uuid4().hex[:12]}@example.com"
    other_email = f"step4_other_{uuid.uuid4().hex[:12]}@example.com"

    owner_id = None
    other_id = None
    trip_id = None

    client = app.test_client()

    try:
        # 1. Register owner account.
        response = client.post(
            "/api/auth/register",
            json={
                "name": "Step 4 Owner",
                "email": owner_email,
                "password": PASSWORD,
            },
        )

        check(response.status_code == 201, "Owner registration works")

        owner_data = response.get_json()
        owner_id = owner_data["user"]["id"]

        owner_headers = {
            "Authorization": f"Bearer {owner_data['token']}"
        }

        # 2. Register another account.
        response = client.post(
            "/api/auth/register",
            json={
                "name": "Step 4 Other User",
                "email": other_email,
                "password": PASSWORD,
            },
        )

        check(response.status_code == 201, "Second account registration works")

        other_data = response.get_json()
        other_id = other_data["user"]["id"]

        other_headers = {
            "Authorization": f"Bearer {other_data['token']}"
        }

        # 3. Create trip.
        response = client.post(
            "/api/trips",
            headers=owner_headers,
            json={
                "trip_name": "Step 4 Integration Trip",
                "start_date": "2027-02-01",
                "end_date": "2027-02-07",
            },
        )

        check(response.status_code == 201, "Trip creation works")

        trip_id = response.get_json()["id"]

        # 4. Verify trip list.
        response = client.get(
            "/api/trips",
            headers=owner_headers,
        )

        check(response.status_code == 200, "Trip list works")

        check(
            any(item["id"] == trip_id for item in response.get_json()),
            "Created trip appears in trip list",
        )

        # 5. Edit trip.
        response = client.put(
            f"/api/trips/{trip_id}",
            headers=owner_headers,
            json={
                "trip_name": "Updated Integration Trip",
                "start_date": "2027-03-01",
                "end_date": "2027-03-05",
            },
        )

        check(response.status_code == 200, "Trip editing works")

        # 6. Verify edited information.
        response = client.get(
            f"/api/trips/{trip_id}",
            headers=owner_headers,
        )

        check(response.status_code == 200, "Trip details load")

        trip = response.get_json()

        check(
            trip["trip_name"] == "Updated Integration Trip",
            "Updated trip name is saved",
        )

        check(
            trip["start_date"] == "2027-03-01",
            "Updated start date is saved",
        )

        check(
            trip["end_date"] == "2027-03-05",
            "Updated end date is saved",
        )

        # 7. Reject invalid date range.
        response = client.put(
            f"/api/trips/{trip_id}",
            headers=owner_headers,
            json={
                "start_date": "2027-03-20",
                "end_date": "2027-03-10",
            },
        )

        check(
            response.status_code == 400,
            "Invalid date range is rejected",
        )

        # 8. Reject blank trip name.
        response = client.put(
            f"/api/trips/{trip_id}",
            headers=owner_headers,
            json={"trip_name": "   "},
        )

        check(
            response.status_code == 400,
            "Blank trip name is rejected",
        )

        # 9. Add two destinations.
        for place_id in place_ids:
            response = client.post(
                f"/api/trips/{trip_id}/places",
                headers=owner_headers,
                json={
                    "place_id": place_id,
                    "day_number": 1,
                },
            )

            check(
                response.status_code == 201,
                "Destination added successfully",
            )

        # 10. Reject duplicate destination.
        response = client.post(
            f"/api/trips/{trip_id}/places",
            headers=owner_headers,
            json={
                "place_id": place_ids[0],
                "day_number": 1,
            },
        )

        check(
            response.status_code == 409,
            "Duplicate destination is rejected",
        )

        # 11. Read trip destination IDs.
        response = client.get(
            f"/api/trips/{trip_id}",
            headers=owner_headers,
        )

        trip = response.get_json()
        day_one = next(
            day for day in trip["days"]
            if day["day"] == 1
        )

        destinations = day_one["places"]

        check(
            len(destinations) == 2,
            "Both destinations appear in Day 1",
        )

        first_id = destinations[0]["id"]
        second_id = destinations[1]["id"]

        # 12. Reorder destinations.
        response = client.put(
            f"/api/trips/{trip_id}/places/reorder",
            headers=owner_headers,
            json={
                "day_number": 1,
                "place_ids": [second_id, first_id],
            },
        )

        check(response.status_code == 200, "Destination reordering works")

        # 13. Verify saved order.
        response = client.get(
            f"/api/trips/{trip_id}",
            headers=owner_headers,
        )

        saved = response.get_json()["days"][0]["places"]
        saved_ids = [item["id"] for item in saved]

        check(
            saved_ids == [second_id, first_id],
            "Reordered destination sequence is saved",
        )

        # 14. Reject duplicate reorder IDs.
        response = client.put(
            f"/api/trips/{trip_id}/places/reorder",
            headers=owner_headers,
            json={
                "day_number": 1,
                "place_ids": [first_id, first_id],
            },
        )

        check(
            response.status_code == 400,
            "Duplicate reorder IDs are rejected",
        )

        # 15. Reject incomplete reorder list.
        response = client.put(
            f"/api/trips/{trip_id}/places/reorder",
            headers=owner_headers,
            json={
                "day_number": 1,
                "place_ids": [first_id],
            },
        )

        check(
            response.status_code == 400,
            "Incomplete reorder list is rejected",
        )

        # 16. Check ownership protection.
        response = client.get(
            f"/api/trips/{trip_id}",
            headers=other_headers,
        )

        check(
            response.status_code == 404,
            "Other user cannot access this trip",
        )

        response = client.put(
            f"/api/trips/{trip_id}",
            headers=other_headers,
            json={"trip_name": "Unauthorized Edit"},
        )

        check(
            response.status_code == 404,
            "Other user cannot edit this trip",
        )

        response = client.delete(
            f"/api/trips/{trip_id}",
            headers=other_headers,
        )

        check(
            response.status_code == 404,
            "Other user cannot delete this trip",
        )

        # 17. Remove one destination.
        response = client.delete(
            f"/api/trips/{trip_id}/places/{second_id}",
            headers=owner_headers,
        )

        check(
            response.status_code == 200,
            "Destination removal works",
        )

        response = client.get(
            f"/api/trips/{trip_id}",
            headers=owner_headers,
        )

        remaining = response.get_json()["days"][0]["places"]

        check(
            len(remaining) == 1,
            "Removed destination disappears",
        )

        check(
            remaining[0]["id"] == first_id,
            "Remaining destination is preserved",
        )

        # 18. Delete trip.
        response = client.delete(
            f"/api/trips/{trip_id}",
            headers=owner_headers,
        )

        check(response.status_code == 200, "Trip deletion works")

        trip_id = None

        print("\n====================================")
        print(" ALL STEP 4 TESTS PASSED!")
        print("====================================")

    finally:
        # Remove temporary trip if a test fails.
        if trip_id and ObjectId.is_valid(trip_id):
            trip_object_id = ObjectId(trip_id)

            db.trip_places.delete_many({
                "trip_id": trip_object_id
            })

            db.trips.delete_one({
                "_id": trip_object_id
            })

        # Remove temporary accounts.
        for user_id in (owner_id, other_id):
            if user_id and ObjectId.is_valid(user_id):
                db.users.delete_one({
                    "_id": ObjectId(user_id)
                })


if __name__ == "__main__":
    run_test()
