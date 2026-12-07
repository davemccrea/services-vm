#!/bin/bash
# Re-run the one-off download every 30 min while iCloud is still indexing the library.
cd ~/stacks/icloudpd
for i in $(seq 1 48); do
  docker compose up -d >/dev/null 2>&1
  docker wait icloudpd >/dev/null
  if docker compose logs --since 35m 2>&1 | grep -q "has not finished indexing"; then
    echo "$(date -Is) still indexing (try $i)"; sleep 1800; continue
  fi
  echo "$(date -Is) run ended: $(docker compose logs --tail 3 2>&1 | grep -E "INFO|ERROR|CRITICAL" | tail -1)"; exit 0
done
echo "$(date -Is) gave up after 24 h"
