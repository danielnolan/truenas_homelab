#!/bin/sh
# Usage: backrest-passwd.sh <user>
# Enables Backrest login and sets a new random password for <user>, prints it
# once. Edits config.json directly with Backrest stopped, so it also works as a
# reset when the current password is lost.
set -eu
user="${1:?usage: $0 <user>}"
f="$(cd "$(dirname "$0")" && pwd)/backrest/config/config.json"
me=$(id -u)
pw=$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')
restore() {
  midclt call -j filesystem.chown "{\"path\": \"$f\", \"uid\": 0, \"gid\": 0}" >/dev/null 2>&1 || true
  midclt call -j app.start backrest >/dev/null 2>&1 || true
}
midclt call -j app.stop backrest >/dev/null 2>&1
trap restore EXIT
midclt call -j filesystem.chown "{\"path\": \"$f\", \"uid\": $me, \"gid\": $me}" >/dev/null 2>&1
PW="$pw" U="$user" F="$f" python3 - <<'PY'
import os, json, base64, bcrypt
f, u = os.environ["F"], os.environ["U"]
c = json.load(open(f))
h = base64.b64encode(bcrypt.hashpw(os.environ["PW"].encode(), bcrypt.gensalt())).decode()
a = c.setdefault("auth", {})
a["disabled"] = False
a["users"] = [x for x in a.get("users", []) if x.get("name") != u] + [{"name": u, "passwordBcrypt": h}]
c["modno"] = c.get("modno", 0) + 1
with open(f, "w") as fh:
    json.dump(c, fh, indent=2)
PY
echo
echo "Backrest login:  $user / $pw"
echo "Save it in your password manager now; it isn't stored anywhere else."
