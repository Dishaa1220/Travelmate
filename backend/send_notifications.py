"""
send_notifications.py  -  create new alerts for everyone who has the app installed,
and push them to their phones.

Run from the backend folder (virtual environment active):
    python send_notifications.py

It is safe to run as often as you like: an alert is only ever created once.
To run it automatically, make a Windows Task Scheduler task that runs this command
every hour or so. (Without it, alerts still appear when the user opens the bell.)

Push needs Firebase Admin. If your login code already initialises it, nothing to do.
Otherwise set FIREBASE_CREDENTIALS_PATH (or GOOGLE_APPLICATION_CREDENTIALS) in .env to
your service-account JSON file. That file is a secret: never commit it.
"""
import os

from dotenv import load_dotenv

load_dotenv()

from app import app  # noqa: E402  (also loads the login code)
from extensions import db  # noqa: E402
from routes.notifications import (  # noqa: E402
    ensure_notification_indexes,
    firebase_messaging,
    generate_for_user,
    push_to_user,
)


def init_firebase_if_needed():
    """Only used by this stand-alone script, never inside the running server."""
    if firebase_messaging() is not None:
        return True
    path = os.getenv("FIREBASE_CREDENTIALS_PATH") or os.getenv("GOOGLE_APPLICATION_CREDENTIALS")
    if not path or not os.path.isfile(path):
        return False
    import firebase_admin
    from firebase_admin import credentials
    firebase_admin.initialize_app(credentials.Certificate(path))
    return True


def main():
    with app.app_context():
        ensure_notification_indexes()
        push_ready = init_firebase_if_needed()
        if not push_ready:
            print("Firebase is not set up here: alerts will be created, but no push is sent.")

        users = db.device_tokens.distinct("user_id")
        created = pushed = 0
        for user_id in users:
            for note in generate_for_user(user_id):
                created += 1
                if push_ready:
                    data = dict(note.get("data", {}), kind=note["kind"], notification_id=str(note["_id"]))
                    pushed += push_to_user(user_id, note["title"], note["body"], data)
        print(f"Checked {len(users)} user(s). New alerts: {created}. Pushes delivered: {pushed}.")


if __name__ == "__main__":
    main()