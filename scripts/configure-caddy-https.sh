#!/usr/bin/env bash
set -euo pipefail

DOMAIN=""
AUTO_RESTART=true

usage() {
  cat <<'USAGE'
Configure Caddy HTTPS for OpenMinutes.

Usage:
  sudo bash configure-caddy-https.sh --domain meetings.example.com

Options:
  --domain DOMAIN    Fully qualified public domain name
  --no-restart       Configure files but do not restart OpenMinutes
  -h, --help         Show this help

This script:
- installs Caddy;
- creates /etc/caddy/Caddyfile;
- sets OPENMINUTES_PUBLIC_URL=https://DOMAIN in /opt/openminutes/.env;
- adds compose.override.yaml to bind OpenMinutes to localhost;
- restarts Docker Compose;
- expects an existing DNS A record and public TCP ports 80 and 443.
USAGE
}

fail() { echo "Error: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --domain) DOMAIN="$2"; shift 2 ;;
    --no-restart) AUTO_RESTART=false; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Unknown option: $1" ;;
  esac
done

if [[ -z "$DOMAIN" ]]; then
  read -r -p "Fully qualified public domain name (for example meetings.example.com): " DOMAIN
fi

DOMAIN=$(printf '%s' "$DOMAIN" | xargs | tr '[:upper:]' '[:lower:]')
DOMAIN=${DOMAIN%/}
DOMAIN=${DOMAIN#https://}
DOMAIN=${DOMAIN#http://}
DOMAIN=${DOMAIN%%/*}

[[ "$DOMAIN" == *.* ]] || fail "Enter a fully qualified domain name."
[[ "$DOMAIN" =~ ^[a-z0-9.-]+$ ]] || fail "Domain contains unsupported characters."
[[ "$(id -u)" -eq 0 ]] || fail "Run this script with sudo or as root."

apt-get update
apt-get install -y ca-certificates curl apt-transport-https debian-keyring debian-archive-keyring

if ! command -v caddy >/dev/null 2>&1; then
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update
  apt-get install -y caddy
fi

OPENMINUTES_DIR="/opt/openminutes"
[[ -f "$OPENMINUTES_DIR/compose.yaml" ]] || fail "OpenMinutes compose.yaml was not found in $OPENMINUTES_DIR."
[[ -f "$OPENMINUTES_DIR/.env" ]] || fail "OpenMinutes .env was not found in $OPENMINUTES_DIR."

cd "$OPENMINUTES_DIR"

cat > compose.override.yaml <<'YAML'
services:
  web:
    ports:
      - "127.0.0.1:${OPENMINUTES_PORT:-3000}:3000"
YAML

if grep -q '^OPENMINUTES_PUBLIC_URL=' .env; then
  sed -i "s|^OPENMINUTES_PUBLIC_URL=.*|OPENMINUTES_PUBLIC_URL=https://$DOMAIN|" .env
else
  printf '\nOPENMINUTES_PUBLIC_URL=https://%s\n' "$DOMAIN" >> .env
fi

cat > /etc/caddy/Caddyfile <<CADDY
$DOMAIN {
  reverse_proxy 127.0.0.1:3000
}
CADDY

caddy validate --config /etc/caddy/Caddyfile
systemctl enable caddy
systemctl restart caddy

if [[ "$AUTO_RESTART" == true ]]; then
  docker compose up -d
fi

echo "Configured Caddy for https://$DOMAIN"
echo "Required DNS: create an A record for $DOMAIN pointing to this VM public IP."
echo "Required firewall: allow TCP ports 80 and 443."
echo "OpenMinutes is now published through Caddy; port 3000 is bound to localhost."
