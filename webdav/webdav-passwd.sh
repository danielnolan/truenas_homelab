#!/bin/sh
# Usage: webdav-passwd.sh <user>
# Sets a new random password for an existing WebDAV user, prints it once,
# and restarts the webdav app. Other users are untouched.
set -eu
user="${1:?usage: $0 <user>}"
f="$(cd "$(dirname "$0")" && pwd)/config/config.yml"
pw=$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')
PW="$pw" U="$user" F="$f" python3 - <<'PY'
import os, re, bcrypt
f, u = os.environ["F"], os.environ["U"]
h = bcrypt.hashpw(os.environ["PW"].encode(), bcrypt.gensalt(prefix=b"2a")).decode()
s = open(f).read()
pat = re.compile(r'(- username: ' + re.escape(u) + r'\n\s+password: ")[^"]*(")')
if not pat.search(s):
    raise SystemExit("no such user: " + u)
open(f, "w").write(pat.sub(lambda m: m.group(1) + "{bcrypt}" + h + m.group(2), s))
PY
midclt call -j app.stop webdav >/dev/null 2>&1
midclt call -j app.start webdav >/dev/null 2>&1
echo
echo "New WebDAV password for $user:  $pw"
echo "Save it in your password manager now; it isn't stored anywhere else."
