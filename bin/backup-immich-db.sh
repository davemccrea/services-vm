#!/bin/bash
# Copy Immich's newest nightly database dump (albums, favourites, faces, users,
# shared links) to the NAS, where the Pictures/David Borg jobs (off-site and
# local, 03:30) keep its history. Immich writes the dump at 02:00; this runs at 02:45.
# The _ prefix keeps the folder out of Immich. Restore: see Immich's docs,
# "Backup and Restore" (gunzip the dump into a fresh database).
set -euo pipefail
src=$(ls -t "$(dirname "$0")"/../immich/library/backups/immich-db-backup-*.sql.gz | head -1)
# shortcut: a dump older than a day means Immich's backup job failed; say so, still copy what there is
[ -n "$(find "$src" -mmin -1440)" ] || echo "WARNING: newest Immich dump is over a day old: $src" >&2
dst=/mnt/Pictures/David/_Immich
mkdir -p "$dst"
cp "$src" "$dst/.immich-db-latest.sql.gz.tmp"
gzip -t "$dst/.immich-db-latest.sql.gz.tmp"     # don't replace a good copy with a broken one
mv "$dst/.immich-db-latest.sql.gz.tmp" "$dst/immich-db-latest.sql.gz"
echo "$(date -Is) copied $(basename "$src") ($(du -h "$src" | cut -f1))"
