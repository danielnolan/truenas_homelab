#!/bin/sh
# Writes ZFS pool stats for node-exporter's textfile collector
# (node-exporter doesn't report pool size/capacity or scrubs itself).
# Run by a TrueNAS cron job (System > Advanced > Cron Jobs) every 5 minutes as truenas_admin.
set -eu
dir="$(cd "$(dirname "$0")" && pwd)/textfile"
out=$dir/zpool.prom
tmp=$out.$$
mkdir -p "$dir"
{
  echo "# HELP zfs_pool_info_bytes Pool size, allocated and free bytes (raw, incl. parity)."
  echo "# TYPE zfs_pool_info_bytes gauge"
  zpool list -Hp -o name,size,allocated,free | while read -r p size alloc free; do
    echo "zfs_pool_info_bytes{zpool=\"$p\",kind=\"size\"} $size"
    echo "zfs_pool_info_bytes{zpool=\"$p\",kind=\"allocated\"} $alloc"
    echo "zfs_pool_info_bytes{zpool=\"$p\",kind=\"free\"} $free"
  done
  echo "# TYPE zfs_pool_capacity_percent gauge"
  zpool list -Hp -o name,capacity | while read -r p cap; do
    echo "zfs_pool_capacity_percent{zpool=\"$p\"} $cap"
  done
  echo "# TYPE zfs_pool_fragmentation_percent gauge"
  zpool list -Hp -o name,fragmentation | while read -r p frag; do
    [ "$frag" = "-" ] || echo "zfs_pool_fragmentation_percent{zpool=\"$p\"} $frag"
  done
  echo "# HELP zfs_pool_errors Sum of READ/WRITE/CKSUM error counters over the pool's devices."
  echo "# TYPE zfs_pool_errors gauge"
  for p in $(zpool list -H -o name); do
    zpool status -p "$p" | awk -v p="$p" '
      $1 ~ /^(NAME|errors:|pool:|state:|scan:|config:)$/ {next}
      NF>=5 && $3 ~ /^[0-9]+$/ && $4 ~ /^[0-9]+$/ && $5 ~ /^[0-9]+$/ {e+=$3+$4+$5}
      END {printf "zfs_pool_errors{zpool=\"%s\"} %d\n", p, e}'
  done
  echo "# HELP zfs_pool_last_scrub_timestamp_seconds When the last scrub finished."
  echo "# TYPE zfs_pool_last_scrub_timestamp_seconds gauge"
  for p in $(zpool list -H -o name); do
    when=$(zpool status "$p" | sed -n 's/^ *scan: scrub .* on //p')
    if [ -n "$when" ]; then
      echo "zfs_pool_last_scrub_timestamp_seconds{zpool=\"$p\"} $(date -d "$when" +%s)"
    fi
  done
  echo "# TYPE zfs_pool_textfile_timestamp_seconds gauge"
  echo "zfs_pool_textfile_timestamp_seconds $(date +%s)"
} > "$tmp"
mv "$tmp" "$out"
