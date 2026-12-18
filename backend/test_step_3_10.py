
import uuid
import requests

BASE_URL = "http://127.0.0.1:5000/api"

print("\n================================")
print(" TRAVELMATE STEP 3.10 TEST")
print("================================\n")

# Test 1: Check backend health
try:
    health = requests.get(
        f"{BASE_URL}/health",
        timeout=10
    )
    print("1. Backend health:", health.status_code)
    assert health.status_code == 200, "Backend is not healthy"

    # Test 2: Automatically register a temporary account
    email = f"step310_{uuid.uuid4().hex[:12]}@example.com"

    register = requests.post(
        f"{BASE_URL}/auth/register",
        json={
            "name": "Step 3.10 Test",
            "email": email,
            "password": "Test@123456"
        },
        timeout=15
    )

    print("2. Temporary account registration:", register.status_code)

    assert register.status_code == 201, (
        f"Registration failed: {register.text}"
    )

    token = register.json().get("token")
    assert token, "Token missing from registration response"

    headers = {
        "Authorization": f"Bearer {token}"
    }

    print("   JWT token received automatically.")

    # Test 3: Invalid trip name
    invalid_name = requests.post(
        f"{BASE_URL}/trips",
        headers=headers,
        json={"trip_name": 123},
        timeout=15
    )

    print("\n3. Invalid trip name:", invalid_name.status_code)

    assert invalid_name.status_code == 400, (
        f"Expected 400, received {invalid_name.status_code}: "
        f"{invalid_name.text}"
    )

    print("   PASS: Invalid trip name rejected.")

    # Test 4: Invalid trip ID
    invalid_id = requests.delete(
        f"{BASE_URL}/trips/invalid-id",
        headers=headers,
        timeout=15
    )

    print("\n4. Invalid trip ID:", invalid_id.status_code)

    assert invalid_id.status_code == 404, (
        f"Expected 404, received {invalid_id.status_code}: "
        f"{invalid_id.text}"
    )

    print("   PASS: Invalid trip ID rejected.")

    print("\n================================")
    print(" ALL STEP 3.10 TESTS PASSED!")
    print("================================")

except requests.exceptions.RequestException as error:
    print("\nCONNECTION ERROR:", error)

except AssertionError as error:
    print("\nTEST FAILED:", error)

except Exception as error:
    print("\nUNEXPECTED ERROR:", error)
