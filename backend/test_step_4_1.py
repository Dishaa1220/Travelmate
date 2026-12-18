
import uuid
import requests

BASE_URL = "http://127.0.0.1:5000/api"

def check(condition, message):
    if not condition:
        raise AssertionError(message)
    print(f"PASS: {message}")

print("\n================================")
print(" TRAVELMATE STEP 4.1 TEST")
print("================================")

try:
    # Register a temporary account and obtain a token.
    email = f"step41_{uuid.uuid4().hex[:12]}@example.com"

    response = requests.post(
        f"{BASE_URL}/auth/register",
        json={
            "name": "Step 4.1 Test",
            "email": email,
            "password": "Test@123456"
        },
        timeout=15
    )

    check(response.status_code == 201, "Temporary account registered")

    token = response.json()["token"]
    headers = {"Authorization": f"Bearer {token}"}

    # Create a trip.
    response = requests.post(
        f"{BASE_URL}/trips",
        headers=headers,
        json={
            "trip_name": "Original Test Trip",
            "start_date": "2027-01-10",
            "end_date": "2027-01-15"
        },
        timeout=15
    )

    check(response.status_code == 201, "Trip created")

    trip_id = response.json()["id"]

    # Update the trip.
    response = requests.put(
        f"{BASE_URL}/trips/{trip_id}",
        headers=headers,
        json={
            "trip_name": "Updated Test Trip",
            "start_date": "2027-02-01",
            "end_date": "2027-02-07"
        },
        timeout=15
    )

    print("\nUPDATE RESPONSE STATUS:", response.status_code)
    print("UPDATE RESPONSE BODY:", response.text)

    check(
        response.status_code == 200,
        "Trip update endpoint works"
    )

    # Verify saved changes.
    response = requests.get(
        f"{BASE_URL}/trips/{trip_id}",
        headers=headers,
        timeout=15
    )

    check(response.status_code == 200, "Updated trip can be retrieved")

    trip = response.json()

    check(
        trip["trip_name"] == "Updated Test Trip",
        "Updated trip name is saved"
    )

    check(
        trip["start_date"] == "2027-02-01",
        "Updated start date is saved"
    )

    check(
        trip["end_date"] == "2027-02-07",
        "Updated end date is saved"
    )

    # Invalid date range must be rejected.
    response = requests.put(
        f"{BASE_URL}/trips/{trip_id}",
        headers=headers,
        json={
            "trip_name": "Invalid Date Test",
            "start_date": "2027-03-20",
            "end_date": "2027-03-10"
        },
        timeout=15
    )

    check(
        response.status_code == 400,
        "Invalid date range is rejected"
    )

    # Nonexistent trip must return 404.
    response = requests.put(
        f"{BASE_URL}/trips/000000000000000000000000",
        headers=headers,
        json={"trip_name": "Should Not Save"},
        timeout=15
    )

    check(
        response.status_code == 404,
        "Nonexistent trip cannot be updated"
    )

    print("\n================================")
    print(" ALL STEP 4.1 TESTS PASSED!")
    print("================================")

except Exception as error:
    print("\nTEST FAILED:", error)
