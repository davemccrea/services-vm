#!/bin/sh
# Delete SABnzbd downloads that have stalled or failed. Run daily from cron.
set -u
DAYS=7
cd "$(dirname "$0")/../shared" || exit 1
for d in incomplete-downloads/* downloads/_FAILED_*; do
  [ -e "$d" ] || continue
  # still active if any file inside changed in the last $DAYS days
  [ -n "$(find "$d" -mtime -$DAYS -print -quit)" ] && continue
  echo "$(date -Is) removing $d ($(du -sh "$d" | cut -f1))"
  rm -rf -- "$d"
done
