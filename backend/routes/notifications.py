"""
routes/notifications.py  -  Notifications: in-app inbox + optional push (Firebase Cloud Messaging)

GET    /api/notifications?page=&limit=&refresh=1   inbox (also creates any new alerts)
GET    /api/notifications/unread-count             number for the bell badge
POST   /api/notifications/read                     {"ids": ["..."]}  or  {"all": true}
DELETE /api/notifications/<id>
POST   /api/notifications/device-token             {"token": "...", "platform": "android"}
POST   /api/notifications/device-token/remove      {"token": "..."}   (on logout)
POST   /api/notifications/test                     sends YOURSELF a test notification

Alerts are created from real data, once each (a unique key stops repeats):
  trip_soon   a trip starts today, tomorrow or in 2 days
  weather     rain is forecast on days of a trip that starts within 5 days
  finished    a trip ended in the last 30 days ("how was it?", reviews, next places)
  settle      a finished trip still has unsettled group payments

Other code can create one too, for example the companion feature:
    from routes.notifications import notify
    notify(user_id, "companion", "New connect request", "Riya wants to travel with you")

Push: if firebase_admin is already initialised by the login code, new alerts are also
pushed to the user's phones by send_notifications.py (run it on a schedule). If not,
everything still works in the app, only push is skipped.
"""
import logging
import uuid
from datetime import date, datetime, timedelta, timezone

from bson import ObjectId
from flask import Blueprint, g, jsonify, request
from pymongo import ASCENDING, DESCENDING
from pymongo.errors import DuplicateKeyError

from auth_utils import token_required
from extensions import db
from routes.dynamic_itinerary import RAIN_LIMIT, load_days, rain_by_day, trip_length
from routes.group_expenses import compute_balances, suggest_transfers

log = logging.getLogger(__name__)
bp = Blueprint("notifications", __name__, url_prefix="/api/notifications")

SYNC_EVERY = timedelta(minutes=30)   # how often opening the inbox re-checks for new alerts
SOON_DAYS = 2
WEATHER_AHEAD_DAYS = 5               # the free forecast only covers 5 days
FINISHED_WINDOW_DAYS = 30
SETTLE_WINDOW_DAYS = 60
MAX_TOKENS_PER_USER = 10
MAX_LIMIT = 50
DEFAULT_LIMIT = 20


def ensure_notification_indexes():
    """Call once at startup. Safe to call again."""
    db.notifications.create_index([("user_id", ASCENDING), ("dedupe_key", ASCENDING)], unique=True)
    db.notifications.create_index([("user_id", ASCENDING), ("created_at", DESCENDING)])
    db.device_tokens.create_index("token", unique=True)
    db.device_tokens.create_index("user_id")


def error(message, status=400):
    return jsonify({"error": message}), status


def valid_id(value):
    return isinstance(value, str) and ObjectId.is_valid(value)


def day_of(value):
    if isinstance(value, datetime):
        return value.date()
    return value if isinstance(value, date) else None


# ------------------------------------------------------------ creating notifications
def notify(user_id, kind, title, body, data=None, dedupe_key=None):
    """Create one notification. Returns the new document, or None if this
    dedupe_key already exists for the user (so nothing is sent twice)."""
    doc = {
        "user_id": user_id,
        "kind": kind,
        "title": title[:120],
        "body": body[:300],
        "data": {str(k): str(v) for k, v in (data or {}).items()},
        "dedupe_key": dedupe_key or f"{kind}:{uuid.uuid4().hex}",
        "created_at": datetime.now(timezone.utc),
        "read": False,
    }
    try:
        doc["_id"] = db.notifications.insert_one(doc).inserted_id
    except DuplicateKeyError:
        return None
    return doc


def pending_payments(trip_id):
    """(number of payments still to make, total in paise) for a trip's group."""
    expenses = list(db.group_expenses.find({"trip_id": trip_id}))
    if not expenses:
        return 0, 0
    members = [m["_id"] for m in db.trip_members.find({"trip_id": trip_id})]
    settlements = list(db.group_settlements.find({"trip_id": trip_id}))
    balances = compute_balances(members, expenses, settlements)
    transfers = suggest_transfers({m: b["net"] for m, b in balances.items()})
    return len(transfers), sum(p for _, _, p in transfers)


def trip_alerts(trip, user_id, today, add):
    name = trip.get("trip_name") or "your trip"
    data = {"trip_id": trip["_id"], "trip_name": name}
    start, end = day_of(trip.get("start_date")), day_of(trip.get("end_date"))

    # 1) trip starting soon
    if start and 0 <= (start - today).days <= SOON_DAYS:
        gap = (start - today).days
        when = "today" if gap == 0 else "tomorrow" if gap == 1 else f"in {gap} days"
        add("trip_soon", f"{name} starts {when}",
            "Check the weather and your packing list before you leave.",
            data, f"trip_soon:{trip['_id']}:{start.isoformat()}")

    # 2) rain on a trip that starts within the forecast window (or is under way)
    if start and end and end >= today and (start - today).days <= WEATHER_AHEAD_DAYS:
        days = load_days(trip)
        if days:
            rain, _note = rain_by_day(trip, days)
            length = trip_length(trip)
            rainy_dates = sorted(
                start + timedelta(days=d - 1)
                for d, chance in rain.items()
                if d <= length and chance >= RAIN_LIMIT and start + timedelta(days=d - 1) >= today
            )
            if rainy_dates:
                labels = " and ".join(x.strftime("%d %b") for x in rainy_dates[:3])
                add("weather", f"Rain expected during {name}",
                    f"Rain is likely on {labels}. Open Smart re-plan to move outdoor places to a dry day.",
                    data, f"rain:{trip['_id']}:{','.join(x.isoformat() for x in rainy_dates)}")

    # 3) trip finished
    if end and 0 < (today - end).days <= FINISHED_WINDOW_DAYS \
            and db.trip_places.count_documents({"trip_id": trip["_id"]}):
        add("finished", f"How was {name}?",
            "Rate the places you visited and see where you could go next.",
            data, f"finished:{trip['_id']}")

    # 4) group payments still open after the trip
    if end and 0 < (today - end).days <= SETTLE_WINDOW_DAYS:
        count, total = pending_payments(trip["_id"])
        if count:
            add("settle", f"Pending payments: {name}",
                f"{count} payment{'s' if count != 1 else ''} "
                f"(₹{total / 100:,.2f}) still to settle in your group.",
                data, f"settle:{trip['_id']}:{total}")


def generate_for_user(user_id, today=None):
    """Create any alerts the user does not have yet. Returns the new ones.
    Safe to run as often as you like."""
    today = today or date.today()
    created = []

    def add(kind, title, body, data, key):
        note = notify(user_id, kind, title, body, data, key)
        if note:
            created.append(note)

    for trip in db.trips.find({"user_id": user_id}):
        try:
            trip_alerts(trip, user_id, today, add)
        except Exception:   # one broken trip must not stop the others
            log.exception("Notification check failed for trip %s", trip.get("_id"))
    return created


def maybe_sync(user_id, force=False):
    user = db.users.find_one({"_id": user_id}, {"notif_synced_at": 1}) or {}
    last, now = user.get("notif_synced_at"), datetime.now(timezone.utc)
    if not force and isinstance(last, datetime):
        if last.tzinfo is None:
            last = last.replace(tzinfo=timezone.utc)
        if now - last < SYNC_EVERY:
            return 0
    db.users.update_one({"_id": user_id}, {"$set": {"notif_synced_at": now}})
    return len(generate_for_user(user_id))


# ------------------------------------------------------------ push (optional)
def firebase_messaging():
    """The firebase_admin messaging module, but only when the login code has
    already initialised Firebase. We never initialise it ourselves."""
    try:
        import firebase_admin
        from firebase_admin import messaging
        firebase_admin.get_app()
    except (ImportError, ValueError):
        return None
    return messaging


def push_to_user(user_id, title, body, data=None):
    """Send a push to all of the user's phones. Returns how many were delivered."""
    tokens = [t["token"] for t in db.device_tokens.find({"user_id": user_id})]
    messaging = firebase_messaging()
    if not tokens or messaging is None:
        return 0
    try:
        message = messaging.MulticastMessage(
            tokens=tokens,
            notification=messaging.Notification(title=title, body=body),
            data={str(k): str(v) for k, v in (data or {}).items()},
        )
        send = getattr(messaging, "send_each_for_multicast", None) or messaging.send_multicast
        response = send(message)
        dead = (messaging.UnregisteredError, messaging.SenderIdMismatchError)
        for token, result in zip(tokens, response.responses):
            if not result.success and isinstance(result.exception, dead):
                db.device_tokens.delete_one({"token": token})   # phone uninstalled the app
        return response.success_count
    except Exception:
        log.exception("Push notification failed")
        return 0


# ------------------------------------------------------------ routes
def note_json(n):
    created = n.get("created_at")
    return {
        "id": str(n["_id"]), "kind": n["kind"], "title": n["title"], "body": n["body"],
        "data": n.get("data", {}), "read": bool(n.get("read")),
        "created_at": created.isoformat() if isinstance(created, datetime) else None,
    }


def unread_count(user_id):
    return db.notifications.count_documents({"user_id": user_id, "read": False})


@bp.get("")
@token_required
def inbox():
    try:
        page = max(1, int(request.args.get("page", 1)))
        limit = min(MAX_LIMIT, max(1, int(request.args.get("limit", DEFAULT_LIMIT))))
    except ValueError:
        return error("page and limit must be numbers.")
    me = ObjectId(g.user_id)
    try:
        maybe_sync(me, force=request.args.get("refresh") == "1")
    except Exception:
        log.exception("Notification sync failed")   # still show what we already have
    items = list(db.notifications.find({"user_id": me})
                 .sort([("created_at", -1), ("_id", -1)]).skip((page - 1) * limit).limit(limit))
    return jsonify({
        "notifications": [note_json(n) for n in items],
        "unread": unread_count(me),
        "total": db.notifications.count_documents({"user_id": me}),
        "page": page,
    }), 200


@bp.get("/unread-count")
@token_required
def unread():
    return jsonify({"unread": unread_count(ObjectId(g.user_id))}), 200


@bp.post("/read")
@token_required
def mark_read():
    me = ObjectId(g.user_id)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("A valid JSON request body is required.")
    if data.get("all") is True:
        db.notifications.update_many({"user_id": me, "read": False}, {"$set": {"read": True}})
    else:
        ids = data.get("ids")
        if not isinstance(ids, list) or not ids or len(ids) > 100 or not all(valid_id(i) for i in ids):
            return error('Send {"ids": [...]} (up to 100 valid ids) or {"all": true}.')
        db.notifications.update_many(
            {"user_id": me, "_id": {"$in": [ObjectId(i) for i in ids]}}, {"$set": {"read": True}})
    return jsonify({"ok": True, "unread": unread_count(me)}), 200


@bp.delete("/<note_id>")
@token_required
def delete_note(note_id):
    if not valid_id(note_id):
        return error("Invalid notification ID.")
    me = ObjectId(g.user_id)
    result = db.notifications.delete_one({"_id": ObjectId(note_id), "user_id": me})
    if result.deleted_count == 0:
        return error("Notification not found.", 404)
    return jsonify({"ok": True, "unread": unread_count(me)}), 200


@bp.post("/device-token")
@token_required
def register_token():
    data = request.get_json(silent=True)
    token = data.get("token") if isinstance(data, dict) else None
    if not isinstance(token, str) or not 20 <= len(token) <= 4096:
        return error("A valid device token is required.")
    platform = data.get("platform") if data.get("platform") in ("android", "ios", "web") else "android"
    me = ObjectId(g.user_id)
    # a phone belongs to whoever logged in last, so the token moves to this user
    db.device_tokens.update_one(
        {"token": token},
        {"$set": {"user_id": me, "platform": platform, "updated_at": datetime.now(timezone.utc)}},
        upsert=True,
    )
    mine = list(db.device_tokens.find({"user_id": me}).sort("updated_at", -1))
    for old in mine[MAX_TOKENS_PER_USER:]:
        db.device_tokens.delete_one({"_id": old["_id"]})
    return jsonify({"ok": True}), 200


@bp.post("/device-token/remove")
@token_required
def remove_token():
    data = request.get_json(silent=True)
    token = data.get("token") if isinstance(data, dict) else None
    if not isinstance(token, str) or not token:
        return error("A device token is required.")
    db.device_tokens.delete_one({"token": token, "user_id": ObjectId(g.user_id)})
    return jsonify({"ok": True}), 200


@bp.post("/test")
@token_required
def send_test():
    me = ObjectId(g.user_id)
    note = notify(me, "test", "Test notification",
                  "If you can read this, notifications are working.")
    pushed = push_to_user(me, note["title"], note["body"], {"kind": "test"})
    return jsonify({"ok": True, "pushed_to_devices": pushed, "unread": unread_count(me)}), 201