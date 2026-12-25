"""
routes/group_expenses.py  -  Split expenses between the people on a trip

Everything lives under /api/trips/<trip_id>/group and needs the login token.
Every call that changes something returns the full, updated state.

GET    /group                         members, expenses, payments, balances, who pays whom
POST   /group/members                 {"name": "Riya"}
DELETE /group/members/<member_id>
POST   /group/expenses                {"description": "Dinner", "amount": 1250.50,
                                       "paid_by": "<member_id>", "split_among": ["<id>", ...]}
DELETE /group/expenses/<expense_id>
POST   /group/settlements             {"from_id": "<id>", "to_id": "<id>", "amount": 400}
DELETE /group/settlements/<settlement_id>

Money is stored as whole paise (integers) so shares never drift.
Equal split: leftover paise go to the first people in the list, so the shares
always add up to exactly the amount.
"""
from datetime import datetime, timezone
from decimal import Decimal, InvalidOperation

from bson import ObjectId
from flask import Blueprint, g, jsonify, request
from pymongo import ASCENDING
from pymongo.errors import DuplicateKeyError

from auth_utils import token_required
from extensions import db
from routes.trips import own_trip

bp = Blueprint("group_expenses", __name__, url_prefix="/api/trips")

MAX_MEMBERS = 20
MAX_ITEMS = 500
MAX_RUPEES = 10_000_000          # one crore per entry
NAME_FIELDS = ("name", "full_name", "username", "first_name")  # never the email


# ------------------------------------------------------------ small helpers
def ensure_group_indexes():
    """Call once at startup. Safe to call again."""
    db.trip_members.create_index(
        [("trip_id", ASCENDING), ("name_key", ASCENDING)], unique=True
    )
    db.group_expenses.create_index([("trip_id", ASCENDING), ("created_at", ASCENDING)])
    db.group_settlements.create_index([("trip_id", ASCENDING), ("created_at", ASCENDING)])


def error(message, status=400):
    return jsonify({"error": message}), status


def valid_id(value):
    return isinstance(value, str) and ObjectId.is_valid(value)


def to_paise(value):
    """Rupees (number or text) -> whole paise. None when invalid.
    Rejects zero, negatives, NaN, huge numbers and more than 2 decimals."""
    if value is None or isinstance(value, bool):
        return None
    try:
        amount = Decimal(str(value).strip())
    except (InvalidOperation, ValueError):
        return None
    if not amount.is_finite() or amount <= 0 or amount > MAX_RUPEES:
        return None
    paise = amount * 100
    if paise != paise.to_integral_value():
        return None
    return int(paise)


def rupees(paise):
    return round(paise / 100, 2)


def clean_name(value):
    if not isinstance(value, str):
        return None
    name = " ".join(value.split())
    return name if 1 <= len(name) <= 30 else None


# ------------------------------------------------------------ the maths
def split_equal(total_paise, member_ids):
    """{member_id: paise}. Shares always add up to total_paise exactly."""
    base, extra = divmod(total_paise, len(member_ids))
    return {mid: base + (1 if i < extra else 0) for i, mid in enumerate(member_ids)}


def compute_balances(member_ids, expenses, settlements):
    """Returns {member_id: {"paid", "share", "net"}} in paise.
    net > 0: the group owes this person.  net < 0: this person owes the group."""
    paid = {m: 0 for m in member_ids}
    share = {m: 0 for m in member_ids}
    for e in expenses:
        if e["paid_by"] in paid:
            paid[e["paid_by"]] += e["amount_paise"]
        for mid, part in split_equal(e["amount_paise"], e["split_among"]).items():
            if mid in share:
                share[mid] += part
    net = {m: paid[m] - share[m] for m in member_ids}
    for s in settlements:
        if s["from_id"] in net and s["to_id"] in net:
            net[s["from_id"]] += s["amount_paise"]   # they paid money out
            net[s["to_id"]] -= s["amount_paise"]     # they received it
    return {m: {"paid": paid[m], "share": share[m], "net": net[m]} for m in member_ids}


def suggest_transfers(net):
    """Who should pay whom to settle everything: biggest debtor pays the
    biggest creditor first. Needs at most (people - 1) payments."""
    creditors = sorted(([m, v] for m, v in net.items() if v > 0),
                       key=lambda x: (-x[1], str(x[0])))
    debtors = sorted(([m, -v] for m, v in net.items() if v < 0),
                     key=lambda x: (-x[1], str(x[0])))
    out, i, j = [], 0, 0
    while i < len(debtors) and j < len(creditors):
        pay = min(debtors[i][1], creditors[j][1])
        out.append((debtors[i][0], creditors[j][0], pay))
        debtors[i][1] -= pay
        creditors[j][1] -= pay
        if debtors[i][1] == 0:
            i += 1
        if creditors[j][1] == 0:
            j += 1
    return out


# ------------------------------------------------------------ database side
def owner_name():
    user = db.users.find_one({"_id": ObjectId(g.user_id)}, {f: 1 for f in NAME_FIELDS}) or {}
    for field in NAME_FIELDS:
        value = user.get(field)
        if isinstance(value, str) and value.strip():
            return clean_name(value) or "Me"
    return "Me"


def ensure_owner_member(trip):
    """The person who made the trip is always the first member."""
    found = db.trip_members.find_one({"trip_id": trip["_id"], "is_owner": True})
    if found:
        return found
    name = owner_name()
    doc = {
        "trip_id": trip["_id"], "name": name, "name_key": name.lower(),
        "is_owner": True, "created_at": datetime.now(timezone.utc),
    }
    try:
        db.trip_members.insert_one(doc)
    except DuplicateKeyError:  # a friend already has this name: use a safe name
        doc.update(name="Me (organiser)", name_key="me (organiser)")
        try:
            db.trip_members.insert_one(doc)
        except DuplicateKeyError:
            pass
    return db.trip_members.find_one({"trip_id": trip["_id"], "is_owner": True})


def load_members(trip):
    ensure_owner_member(trip)
    return list(db.trip_members.find({"trip_id": trip["_id"]}).sort([("is_owner", -1), ("_id", 1)]))


def state_json(trip):
    members = load_members(trip)
    ids = [m["_id"] for m in members]
    names = {m["_id"]: m["name"] for m in members}
    expenses = list(db.group_expenses.find({"trip_id": trip["_id"]}).sort([("created_at", 1), ("_id", 1)]))
    settlements = list(db.group_settlements.find({"trip_id": trip["_id"]}).sort([("created_at", 1), ("_id", 1)]))

    balances = compute_balances(ids, expenses, settlements)
    transfers = suggest_transfers({m: b["net"] for m, b in balances.items()})

    def when(doc):
        t = doc.get("created_at")
        return t.isoformat() if isinstance(t, datetime) else None

    return {
        "members": [{"id": str(m["_id"]), "name": m["name"], "is_owner": bool(m.get("is_owner"))}
                    for m in members],
        "expenses": [{
            "id": str(e["_id"]),
            "description": e["description"],
            "amount": rupees(e["amount_paise"]),
            "paid_by": str(e["paid_by"]),
            "paid_by_name": names.get(e["paid_by"], "Removed member"),
            "split_among": [str(x) for x in e["split_among"]],
            "split_names": [names.get(x, "?") for x in e["split_among"]],
            "created_at": when(e),
        } for e in expenses],
        "settlements": [{
            "id": str(s["_id"]),
            "from_id": str(s["from_id"]), "from_name": names.get(s["from_id"], "?"),
            "to_id": str(s["to_id"]), "to_name": names.get(s["to_id"], "?"),
            "amount": rupees(s["amount_paise"]),
            "created_at": when(s),
        } for s in settlements],
        "balances": [{
            "member_id": str(m), "name": names[m],
            "paid": rupees(b["paid"]), "share": rupees(b["share"]), "net": rupees(b["net"]),
        } for m, b in balances.items()],
        "transfers": [{
            "from_id": str(a), "from_name": names[a],
            "to_id": str(b), "to_name": names[b], "amount": rupees(p),
        } for a, b, p in transfers],
        "total_spent": rupees(sum(e["amount_paise"] for e in expenses)),
    }


def respond(trip, message, status=200):
    body = state_json(trip)
    body["message"] = message
    return jsonify(body), status


def member_ids_of(trip):
    return [m["_id"] for m in load_members(trip)]


# ------------------------------------------------------------ routes
@bp.get("/<trip_id>/group")
@token_required
def get_group(trip_id):
    trip = own_trip(trip_id)
    if not trip:
        return error("Trip not found.", 404)
    return jsonify(state_json(trip)), 200


@bp.post("/<trip_id>/group/members")
@token_required
def add_member(trip_id):
    trip = own_trip(trip_id)
    if not trip:
        return error("Trip not found.", 404)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("A valid JSON request body is required.")
    name = clean_name(data.get("name"))
    if not name:
        return error("Name must be 1 to 30 characters.")
    if len(load_members(trip)) >= MAX_MEMBERS:
        return error(f"A trip can have at most {MAX_MEMBERS} members.")
    try:
        db.trip_members.insert_one({
            "trip_id": trip["_id"], "name": name, "name_key": name.lower(),
            "is_owner": False, "created_at": datetime.now(timezone.utc),
        })
    except DuplicateKeyError:
        return error("Someone with that name is already in the group.", 409)
    return respond(trip, f"{name} added.", 201)


@bp.delete("/<trip_id>/group/members/<member_id>")
@token_required
def remove_member(trip_id, member_id):
    trip = own_trip(trip_id)
    if not trip:
        return error("Trip not found.", 404)
    if not valid_id(member_id):
        return error("Invalid member ID.")
    mid = ObjectId(member_id)
    member = db.trip_members.find_one({"_id": mid, "trip_id": trip["_id"]})
    if not member:
        return error("Member not found.", 404)
    if member.get("is_owner"):
        return error("The trip organiser cannot be removed.")
    used = (
        db.group_expenses.find_one({"trip_id": trip["_id"], "$or": [{"paid_by": mid}, {"split_among": mid}]})
        or db.group_settlements.find_one({"trip_id": trip["_id"], "$or": [{"from_id": mid}, {"to_id": mid}]})
    )
    if used:
        return error("This person is used in expenses or payments. Delete those first.", 409)
    db.trip_members.delete_one({"_id": mid})
    return respond(trip, f"{member['name']} removed.")


@bp.post("/<trip_id>/group/expenses")
@token_required
def add_expense(trip_id):
    trip = own_trip(trip_id)
    if not trip:
        return error("Trip not found.", 404)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("A valid JSON request body is required.")

    description = data.get("description")
    if not isinstance(description, str) or not (1 <= len(description.strip()) <= 80):
        return error("Description must be 1 to 80 characters.")
    paise = to_paise(data.get("amount"))
    if paise is None:
        return error("Amount must be a positive number with at most 2 decimals.")

    members = member_ids_of(trip)
    if not valid_id(data.get("paid_by")) or ObjectId(data["paid_by"]) not in members:
        return error("Choose who paid.")
    paid_by = ObjectId(data["paid_by"])

    split = data.get("split_among", [str(m) for m in members])
    if (not isinstance(split, list) or not split
            or any(not valid_id(x) for x in split) or len(set(split)) != len(split)):
        return error("Choose at least one person to split between.")
    wanted = {ObjectId(x) for x in split}
    if not wanted <= set(members):
        return error("Someone in the split is not part of this trip.")
    split_ids = [m for m in members if m in wanted]   # stored in member order

    if db.group_expenses.count_documents({"trip_id": trip["_id"]}) >= MAX_ITEMS:
        return error("Too many expenses for one trip.")

    db.group_expenses.insert_one({
        "trip_id": trip["_id"], "description": " ".join(description.split()),
        "amount_paise": paise, "paid_by": paid_by, "split_among": split_ids,
        "created_at": datetime.now(timezone.utc),
    })
    return respond(trip, "Expense added.", 201)


@bp.delete("/<trip_id>/group/expenses/<expense_id>")
@token_required
def delete_expense(trip_id, expense_id):
    trip = own_trip(trip_id)
    if not trip:
        return error("Trip not found.", 404)
    if not valid_id(expense_id):
        return error("Invalid expense ID.")
    result = db.group_expenses.delete_one({"_id": ObjectId(expense_id), "trip_id": trip["_id"]})
    if result.deleted_count == 0:
        return error("Expense not found.", 404)
    return respond(trip, "Expense deleted.")


@bp.post("/<trip_id>/group/settlements")
@token_required
def add_settlement(trip_id):
    trip = own_trip(trip_id)
    if not trip:
        return error("Trip not found.", 404)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("A valid JSON request body is required.")
    if not valid_id(data.get("from_id")) or not valid_id(data.get("to_id")):
        return error("Choose who paid and who received.")
    src, dst = ObjectId(data["from_id"]), ObjectId(data["to_id"])
    if src == dst:
        return error("A person cannot pay themselves.")
    members = set(member_ids_of(trip))
    if src not in members or dst not in members:
        return error("Both people must be part of this trip.")
    paise = to_paise(data.get("amount"))
    if paise is None:
        return error("Amount must be a positive number with at most 2 decimals.")
    if db.group_settlements.count_documents({"trip_id": trip["_id"]}) >= MAX_ITEMS:
        return error("Too many payments for one trip.")
    db.group_settlements.insert_one({
        "trip_id": trip["_id"], "from_id": src, "to_id": dst,
        "amount_paise": paise, "created_at": datetime.now(timezone.utc),
    })
    return respond(trip, "Payment recorded.", 201)


@bp.delete("/<trip_id>/group/settlements/<settlement_id>")
@token_required
def delete_settlement(trip_id, settlement_id):
    trip = own_trip(trip_id)
    if not trip:
        return error("Trip not found.", 404)
    if not valid_id(settlement_id):
        return error("Invalid payment ID.")
    result = db.group_settlements.delete_one({"_id": ObjectId(settlement_id), "trip_id": trip["_id"]})
    if result.deleted_count == 0:
        return error("Payment not found.", 404)
    return respond(trip, "Payment deleted.")