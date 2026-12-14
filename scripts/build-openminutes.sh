#!/usr/bin/env bash
set -euo pipefail
umask 077

revision="${1:?A full OpenMinutes commit SHA is required}"
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || {
  echo "Enter a full 40-character lowercase commit SHA." >&2
  exit 1
}
[[ -f .env && -f compose.yaml ]] || {
  echo "Run this script in the OpenMinutes directory containing .env and compose.yaml." >&2
  exit 1
}
if [[ -n "${COMPOSE_FILE:-}" ]] || grep -Eq '^[[:space:]]*(export[[:space:]]+)?COMPOSE_FILE[[:space:]]*=' .env; then
  echo "Custom COMPOSE_FILE is not supported; refusing to alter this deployment." >&2
  exit 1
fi

compose=(docker compose -f compose.yaml)
if [[ -f compose.override.yaml && -f compose.override.yml ]]; then
  echo "Multiple Compose override files found; resolve them before deploying." >&2
  exit 1
elif [[ -f compose.override.yaml ]]; then
  compose+=(-f compose.override.yaml)
elif [[ -f compose.override.yml ]]; then
  compose+=(-f compose.override.yml)
fi

compose_config=$("${compose[@]}" config --format json)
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
  echo "Caddy is not active; refusing to deploy." >&2
  exit 1
}
proxy_check() {
  curl -fsS --noproxy '*' --max-time 5 \
    --connect-to "$proxy_host:443:127.0.0.1:443" \
    "https://$proxy_host/api/version"
}
read_version() {
  python3 -c 'import json, sys; version = json.load(sys.stdin)["version"]; assert isinstance(version, str) and version; print(version)'
}
local_version=$(curl -fsS --noproxy '*' --max-time 5 http://127.0.0.1:3000/api/version | read_version)
proxy_version=$(proxy_check | read_version)
[[ "$local_version" == "$proxy_version" ]] || {
  echo "The local and HTTPS versions differ; refusing to deploy." >&2
  exit 1
}

source_dir=$(mktemp -d "${TMPDIR:-/tmp}/openminutes-source.XXXXXXXX")
echo "Downloading pinned source to $source_dir"
curl -fsSL "https://github.com/clysss/openminutes/archive/$revision.tar.gz" |
  tar -xz --no-same-owner -C "$source_dir" --strip-components=1
source_version=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$source_dir/package.json")
[[ "$source_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "Source has an invalid version; refusing to deploy." >&2
  exit 1
}
echo "Current version: $local_version; source version: $source_version"

running_services=$("${compose[@]}" --profile local ps --status running --services)
services=(web worker bot)
for service in web worker bot; do
  docker build --target "$service" --build-arg "OPENMINUTES_VERSION=$source_version" \
    -t "openminutes-local-$service:$revision" "$source_dir"
done
if grep -Fxq whisper <<< "$running_services"; then
  docker build --build-arg "OPENMINUTES_VERSION=$source_version" \
    -t "openminutes-local-whisper:$revision" "$source_dir/services/whisper"
  services+=(whisper)
fi

mkdir -p backups
backup_dir=$(mktemp -d "$PWD/backups/$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
echo "Backing up to $backup_dir"
install -m 600 .env "$backup_dir/.env"
[[ ! -f compose.local-build.yaml ]] || cp -p compose.local-build.yaml "$backup_dir/compose.local-build.yaml"
"${compose[@]}" exec -T db pg_dump -U openminutes -Fc openminutes > "$backup_dir/database.dump"
"${compose[@]}" run --rm --no-deps -T --interactive=false --user root -v "$backup_dir:/backup" \
  --entrypoint tar web czf /backup/data.tgz -C /data .
[[ -s "$backup_dir/database.dump" && -s "$backup_dir/data.tgz" ]] || {
  echo "A backup is empty; refusing to deploy. Backups: $backup_dir" >&2
  exit 1
}

cat > "$backup_dir/compose.local-build.yaml.new" <<EOF
services:
  web:
    image: openminutes-local-web:$revision
    environment:
      OPENMINUTES_BOT_BROWSER_URL: http://bot:3001
  worker:
    image: openminutes-local-worker:$revision
  bot:
    image: openminutes-local-bot:$revision
EOF
if grep -Fxq whisper <<< "$running_services"; then
  cat >> "$backup_dir/compose.local-build.yaml.new" <<EOF
  whisper:
    image: openminutes-local-whisper:$revision
EOF
fi
deploy=("${compose[@]}" -f "$backup_dir/compose.local-build.yaml.new")
if grep -Fxq whisper <<< "$running_services"; then
  deploy+=(--profile local)
fi
echo "Restarting web, worker and bot. Backups: $backup_dir"
"${deploy[@]}" up -d --no-deps --wait --wait-timeout 300 "${services[@]}"

for service in "${services[@]}"; do
  container=$("${deploy[@]}" ps -q "$service")
  expected=$(docker image inspect --format '{{.Id}}' "openminutes-local-$service:$revision")
  actual=$(docker inspect --format '{{.Image}}' "$container")
  [[ -n "$expected" && "$actual" == "$expected" ]] || {
    echo "The $service container is not running the requested image. Backups: $backup_dir" >&2
    exit 1
  }
done
for ((attempt = 1; attempt <= 60; attempt++)); do
  if systemctl is-active --quiet caddy && \
    current=$(curl -fsS --noproxy '*' --max-time 5 http://127.0.0.1:3000/api/version | read_version) && \
    proxied=$(proxy_check | read_version) && \
    [[ "$current" == "$source_version" && "$proxied" == "$source_version" ]] && \
    "${deploy[@]}" exec -T web node --input-type=module -e '
      import { createHmac } from "node:crypto";
      const token = createHmac("sha256", process.env.OPENMINUTES_SECRET)
        .update("openminutes:google-browser-login").digest("hex");
      const response = await fetch("http://bot:3001/google-browser", {
        headers: { authorization: `Bearer ${token}` },
        signal: AbortSignal.timeout(5000),
      });
      if (!response.ok) process.exit(1);
    '; then
    install -m 600 "$backup_dir/compose.local-build.yaml.new" compose.local-build.yaml
    printf 'OpenMinutes %s, commit %s\nOPENMINUTES_BUILD_DEPLOYED\n' "$source_version" "$revision"
    exit 0
  fi
  sleep 5
done

echo "OpenMinutes, Caddy or the bot browser did not become ready. Backups: $backup_dir" >&2
exit 1
