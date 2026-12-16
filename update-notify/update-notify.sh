#!/bin/sh
# Discord notice when a NAS app has a newer container image. TrueNAS flags
# these in the Apps UI but never raises an alert for custom apps, so this
# reads the same flag. Run daily by a TrueNAS cron job as truenas_admin.
#
# TrueNAS compares each image's tag with its registry digest, so it only
# notices a newer image behind the same tag (:latest, :v3). A pinned version
# or a digest-pinned image never shows an update.
#
# Posts once per newly flagged image, and once when an app's updates are
# applied. The webhook URL lives in .discord-webhook next to this script
# (not in git); the last seen list is kept in .state.
set -eu
dir=$(cd "$(dirname "$0")" && pwd)
url=$(cat "$dir/.discord-webhook")
state="$dir/.state"
touch "$state"

# Refresh TrueNAS's flags now instead of waiting for its daily check.
midclt call app.image.op.check_update >/dev/null

flagged=$(midclt call app.image.query '[["update_available","=",true]]' |
  jq -c '[.[].repo_tags[]]')

# "app image" for every image an app runs that TrueNAS flags as updatable,
# plus catalog apps with a new app version.
current=$(midclt call app.query '[]' '{"select":["name","active_workloads","upgrade_available"]}' |
  jq -r --argjson f "$flagged" '
    .[] | .name as $n
    | ((.active_workloads.images // [])[] | select(. as $i | $f | index($i)) | "\($n) \(.)"),
      (select(.upgrade_available) | "\($n) new app version")' |
  sort -u)

new=$(printf '%s\n' "$current" | comm -13 "$state" - | sed '/^$/d')
gone=$(printf '%s\n' "$current" | comm -23 "$state" - | sed '/^$/d')

post() {
  jq -n --arg c "$1" '{content: $c}' |
    curl -fsS -m 10 --retry 3 -o /dev/null -H 'Content-Type: application/json' --data @- "$url"
}

if [ -n "$new" ]; then
  post "$(printf '**NAS app updates available**\n%s\nUpdate from Apps in the TrueNAS UI.' \
    "$(printf '%s\n' "$new" | sed 's/^\([^ ]*\) \(.*\)/- \1: `\2`/')")"
fi
if [ -n "$gone" ]; then
  post "$(printf '**NAS app updates applied**\n%s' \
    "$(printf '%s\n' "$gone" | sed 's/^\([^ ]*\) \(.*\)/- \1: `\2`/')")"
fi

printf '%s\n' "$current" | sed '/^$/d' > "$state"
