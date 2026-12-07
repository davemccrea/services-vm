#!/bin/bash
# Copy Immich's newest nightly database dump (albums, favourites, faces, users,
# shared links) to the NAS, where the Pictures/David Borg jobs (off-site and
# local, 03:30) keep its history. Immich writes the dump at 02:00; this runs at 02:45.
# The _ prefix keeps the folder out of Immich. Restore: see Immich's docs,
# "Backup and Restore" (the file is plain SQL: no gunzip step).
set -euo pipefail
src=$(ls -t "$(dirname "$0")"/../immich/library/backups/immich-db-backup-*.sql.gz | head -1)
# shortcut: a dump older than a day means Immich's backup job failed; say so, still copy what there is
[ -n "$(find "$src" -mmin -1440)" ] || echo "WARNING: newest Immich dump is over a day old: $src" >&2
dst=/mnt/Pictures/David/_Immich
mkdir -p "$dst"
# Stored uncompressed: a gzip stream changes throughout every night, plain SQL
# only where the data changed, so Borg dedupes it (and compresses it itself).
# gunzip fails on a corrupt dump, and set -e then keeps the previous good copy.
gunzip -c "$src" > "$dst/.immich-db-latest.sql.tmp"
mv "$dst/.immich-db-latest.sql.tmp" "$dst/immich-db-latest.sql"
rm -f "$dst/immich-db-latest.sql.gz"
echo "$(date -Is) copied $(basename "$src") ($(du -h "$dst/immich-db-latest.sql" | cut -f1) uncompressed)"
