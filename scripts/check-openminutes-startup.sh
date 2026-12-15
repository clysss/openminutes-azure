#!/usr/bin/env bash
set -euo pipefail

diagnose() {
  echo "OpenMinutes did not become ready. Recent logs follow."
  if cd /opt/openminutes; then
    docker compose ps --all || echo "Could not retrieve container status."
    docker compose logs --no-color --tail 20 db web worker bot || \
      echo "Could not retrieve container logs."
  fi
  journalctl -u docker -u caddy -n 30 --no-pager || \
    echo "Could not retrieve Docker and Caddy service logs."
}

if ! cd /opt/openminutes; then
  diagnose
  echo "OPENMINUTES_START_FAILED"
  exit 1
fi

service_ready() {
  local container state
  container=$(docker compose ps -q "$1" 2>/dev/null) || return 1
  [[ -n "$container" && "$container" != *$'\n'* ]] || return 1
  state=$(docker inspect --format \
    '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' \
    "$container" 2>/dev/null) || return 1
  [[ "$state" == "running healthy" || "$state" == "running none" ]]
}

for attempt in {1..60}; do
  if systemctl is-active --quiet docker &&
    systemctl is-active --quiet caddy &&
    service_ready db && service_ready web && service_ready worker && service_ready bot &&
    curl -fsS --noproxy '*' --max-time 5 http://127.0.0.1:3000/api/version >/dev/null; then
    echo "OPENMINUTES_START_READY"
    exit 0
  fi
  if (( attempt < 60 )); then
    sleep 5
  fi
done

diagnose
echo "OPENMINUTES_START_FAILED"
exit 1
