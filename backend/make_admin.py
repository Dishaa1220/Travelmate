"""
make_admin.py  -  give or take away the admin role

Run from the backend folder (virtual environment active):
    python make_admin.py you@example.com            make this account an admin
    python make_admin.py you@example.com --remove   take admin away again

The account must already exist: register or log in to the app once with it first.
This is the only way to create the first admin, so nobody can promote themselves.
"""
import argparse
import re
import sys

from dotenv import load_dotenv

load_dotenv()

from extensions import db  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description="Give or remove the admin role.")
    parser.add_argument("email")
    parser.add_argument("--remove", action="store_true", help="remove the admin role")
    args = parser.parse_args()

    pattern = {"$regex": f"^{re.escape(args.email.strip())}$", "$options": "i"}
    matches = list(db.users.find({"email": pattern}, {"role": 1}).limit(2))

    if not matches:
        print("No account with that email. Register or log in to the app once with it, then run this again.")
        sys.exit(1)
    if len(matches) > 1:
        print("More than one account has that email. Nothing was changed.")
        sys.exit(1)

    user = matches[0]
    if args.remove:
        if user.get("role") == "admin" and db.users.count_documents({"role": "admin"}) < 2:
            print("This is the only admin. Make another admin first, then remove this one.")
            sys.exit(1)
        db.users.update_one({"_id": user["_id"]}, {"$set": {"role": "user"}})
        print("Done: that account is now a normal user.")
    else:
        db.users.update_one({"_id": user["_id"]}, {"$set": {"role": "admin"}})
        print("Done: that account is now an admin. Log out and in again in the app.")


if __name__ == "__main__":
    main()