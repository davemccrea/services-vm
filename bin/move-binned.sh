#!/bin/bash
# Move photos binned in Immich (trashed, not offline) out of the library, into
# Pictures/<person>/@Binned/<same path>, so the file is set aside before Immich's
# trash forgets it (auto-empty after 30 days, or "Empty trash").
# Immich and Borg both skip @ folders. Undo: move the file back; every move is
# listed in @Binned/moved-from-<person>.txt.
# Runs nightly from david's crontab. Usage: move-binned.sh [-n]   (-n = dry run)
set -euo pipefail
DRY=0; [ "${1:-}" = "-n" ] && DRY=1
cd "$(dirname "$0")/../immich"
paths=$(docker compose exec -T database psql -U postgres -d immich -At -c \
  "select \"originalPath\" from asset where \"deletedAt\" is not null and status = 'trashed' and \"isOffline\" = false and \"originalPath\" like '/pictures/%/%';")
n=0
while IFS= read -r p; do
  [ -n "$p" ] || continue
  rest=${p#/pictures/}; person=${rest%%/*}; rel=${rest#*/}
  src="/mnt/Pictures/$person/$rel"; bin="/mnt/Pictures/$person/@Binned"
  [ -f "$src" ] || continue                      # already moved (or gone)
  if [ -e "$bin/$rel" ]; then echo "SKIP (exists in @Binned): $person/$rel" >&2; continue; fi
  if [ $DRY = 1 ]; then echo "would move: $person/$rel"; n=$((n+1)); continue; fi
  install -d -m 2770 "$bin/$(dirname "$rel")"
  mv -n "$src" "$bin/$rel"
  printf '%s\t%s\n' "$(date -Is)" "$rel" >> "$bin/moved-from-$person.txt"
  for s in "$src.xmp" "${src%.*}.xmp"; do        # sidecars go with the photo
    if [ -f "$s" ]; then
      mv -n "$s" "$bin/$(dirname "$rel")/"
      printf '%s\t%s\n' "$(date -Is)" "${s#/mnt/Pictures/$person/}" >> "$bin/moved-from-$person.txt"
    fi
  done
  n=$((n+1))
done <<< "$paths"
echo "$(date -Is) binned files moved: $n$([ $DRY = 1 ] && echo ' (dry run)')"
