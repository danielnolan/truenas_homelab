#!/bin/sh
# Healthchecks.io heartbeat for the NAS (check "nas"). Run by a TrueNAS cron job
# every 5 minutes as truenas_admin. Pings success while every pool is healthy,
# otherwise reports a failure with `zpool status -x` as the body.
# The ping URL lives in .hc-ping-url next to this script (not in git).
set -u
url=$(cat "$(dirname "$0")/.hc-ping-url")
status=$(zpool status -x 2>&1)
if [ "$status" = "all pools are healthy" ]; then
  curl -fsS -m 10 --retry 3 -o /dev/null "$url"
else
  curl -fsS -m 10 --retry 3 -o /dev/null --data-raw "$status" "$url/fail"
fi
