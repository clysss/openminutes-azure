#!/usr/bin/env bash
set -euo pipefail
umask 077

tag="${1:?An OpenMinutes version or release line is required}"
[[ "$tag" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || {
  echo "Invalid OpenMinutes version: $tag" >&2
  exit 1
}
[[ -f .env && -f compose.yaml ]] || {
  echo "Run this script in the OpenMinutes directory containing .env and compose.yaml." >&2
  exit 1
}
[[ "$(grep -c '^OPENMINUTES_TAG=' .env || true)" == 1 ]] || {
  echo "Expected exactly one OPENMINUTES_TAG in .env." >&2
  exit 1
}

compose_config=$(docker compose config --format json)
proxy_host=$(printf '%s' "$compose_config" | python3 -c '
import json, re, sys
from urllib.parse import urlsplit

config = json.load(sys.stdin)
url = urlsplit(config["services"]["web"]["environment"]["OPENMINUTES_PUBLIC_URL"])
if (url.scheme != "https" or not url.hostname or url.username or url.password
        or url.port not in (None, 443) or not re.fullmatch(r"[a-zA-Z0-9.-]+", url.hostname)):
    sys.exit("OPENMINUTES_PUBLIC_URL must be an HTTPS URL on port 443.")
print(url.hostname)
')
systemctl is-active --quiet caddy || {
  echo "Caddy is not active; refusing to update." >&2
  exit 1
}
proxy_check() {
  curl -fsS --noproxy '*' --max-time 5 \
    --connect-to "$proxy_host:443:127.0.0.1:443" \
    "https://$proxy_host/api/version"
}
proxy_check >/dev/null || {
  echo "The existing Caddy HTTPS proxy is not responding; refusing to update." >&2
  exit 1
}
running_services=$(docker compose --profile local ps --status running --services)
compose=(docker compose)
if grep -Fxq whisper <<< "$running_services"; then
  compose+=(--profile local)
fi

mkdir -p backups
backup_dir=$(mktemp -d "$PWD/backups/$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
echo "Backing up to $backup_dir"
install -m 600 .env "$backup_dir/.env"
docker compose exec -T db pg_dump -U openminutes -Fc openminutes > "$backup_dir/database.dump"
docker compose run --rm --no-deps -T --interactive=false --user root -v "$backup_dir:/backup" \
  --entrypoint tar web czf /backup/data.tgz -C /data .
[[ -s "$backup_dir/database.dump" && -s "$backup_dir/data.tgz" ]] || {
  echo "A backup is empty; refusing to update. Backups: $backup_dir" >&2
  exit 1
}

sed -i "s/^OPENMINUTES_TAG=.*/OPENMINUTES_TAG=$tag/" .env
"${compose[@]}" pull
"${compose[@]}" up -d --wait --wait-timeout 300

read_version() {
  python3 -c 'import json, sys; version = json.load(sys.stdin)["version"]; assert isinstance(version, str) and version; print(version)'
}

for ((attempt = 1; attempt <= 60; attempt++)); do
  if systemctl is-active --quiet caddy && \
    local_version=$(curl -fsS --noproxy '*' --max-time 5 http://127.0.0.1:3000/api/version | read_version) && \
    proxy_version=$(proxy_check | read_version) && \
    [[ "$local_version" == "$proxy_version" ]] && \
    { [[ "$local_version" == "$tag" ]] || \
      [[ ! "$tag" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$local_version" == "$tag".* ]]; }; then
    printf 'OpenMinutes version: %s\nOPENMINUTES_UPDATE_COMPLETED\n' "$local_version"
    exit 0
  fi
  sleep 5
done

echo "OpenMinutes or its Caddy HTTPS proxy did not report the requested version. Backups: $backup_dir" >&2
exit 1
