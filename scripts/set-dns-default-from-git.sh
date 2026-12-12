#!/usr/bin/env bash
set -euo pipefail

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Run this script from the openminutes-azure repository." >&2
  exit 1
fi

template="azuredeploy.json"
short_sha=$(git rev-parse --short=7 HEAD)
python3 - "$template" "$short_sha" <<'PY'
from pathlib import Path
import json
import sys

path = Path(sys.argv[1])
commit = sys.argv[2]
data = json.loads(path.read_text())
data['parameters']['dnsNameLabel']['defaultValue'] = 'openminutes-' + commit
path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + '\n')
PY

echo "DNS Name Label default: openminutes-$short_sha"
