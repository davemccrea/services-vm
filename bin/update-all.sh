#!/bin/sh
# Pull + recreate every stack, then prune old images. Run weekly from cron.
set -u
# immich ships breaking changes; update it by hand after reading release notes.
SKIP="immich"
cd "$(dirname "$0")/.."
for f in */docker-compose.yml; do
  d=${f%/*}
  case " $SKIP " in *" $d "*) continue ;; esac
  echo "== $d $(date -Is)"
  (cd "$d" && docker compose pull -q --ignore-buildable && docker compose up -d) || echo "!! $d FAILED"
done
docker image prune -f
