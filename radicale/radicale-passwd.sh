#!/bin/sh
# Usage: radicale-passwd.sh <user>
# Sets a new random password for an existing Radicale user, prints it once,
# and restarts the radicale app. Other users are untouched.
set -eu
user="${1:?usage: $0 <user>}"
f="$(cd "$(dirname "$0")" && pwd)/config/users"
grep -q "^${user}:" "$f" || { echo "no such user: $user" >&2; exit 1; }
cp "$f" "$f.bak"
pw=$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')
hash=$(PW="$pw" python3 -c 'import os,bcrypt; print(bcrypt.hashpw(os.environ["PW"].encode(), bcrypt.gensalt()).decode())')
tmp=$(mktemp "$f.XXXX")
awk -F: -v u="$user" -v h="$hash" 'BEGIN{OFS=":"} $1==u{$0=u":"h} {print}' "$f" > "$tmp"
chmod --reference="$f" "$tmp"; mv "$tmp" "$f"
midclt call -j app.stop radicale >/dev/null 2>&1
midclt call -j app.start radicale >/dev/null 2>&1
echo
echo "New password for $user:  $pw"
echo "Save it in your password manager now; it isn't stored anywhere else."
