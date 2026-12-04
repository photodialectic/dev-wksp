#!/usr/bin/env bash
# Upgrade pinned Python tools in requirements.txt.
#
# Every line is a "name==version" pin. Latest is read from PyPI's JSON API and
# only lines with a newer version are rewritten (order and formatting kept).
#
# Usage:
#   scripts/upgrade-python.sh            # dry-run: show what WOULD change
#   scripts/upgrade-python.sh APPLY=1    # bump pins to latest
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
require_exists curl python3

REQ="$REPO_ROOT/requirements.txt"

log "checking Python dependency updates..."
PATCHED="$(mktemp)"
trap 'rm -f "$PATCHED"' EXIT

python3 - "$REQ" "$PATCHED" <<'PY'
import json, sys, urllib.request

req, dst = sys.argv[1:3]
lines = open(req).read().splitlines()
changed = []
for i, line in enumerate(lines):
    if '==' not in line:
        continue
    name, current = line.split('==', 1)
    name = name.strip()
    try:
        with urllib.request.urlopen(f'https://pypi.org/pypi/{name}/json', timeout=60) as r:
            latest = json.load(r)['info']['version']
    except Exception as e:
        print(f'  [warn] {name}: PyPI lookup failed ({e}) — skipping')
        continue
    if current != latest:
        changed.append((name, current, latest))
        lines[i] = f'{name}=={latest}'

if not changed:
    print('all Python dependencies already at their latest pins')
    sys.exit(0)

with open(dst, 'w') as f:
    f.write('\n'.join(lines) + '\n')

print('Python updates pending:')
for name, before, after in changed:
    print(f'  {name}: {before} -> {after}')
PY

if [[ $? -ne 0 ]]; then
  log "Python dependencies are already up to date."
  exit 0
fi

diff -u --label "requirements.txt (current)" --label "requirements.txt (proposed)" "$REQ" "$PATCHED" || true

if [[ "${APPLY:-}" == "1" ]]; then
  cp "$PATCHED" "$REQ"
  log "updated $REQ"
else
  log "dry-run: no changes written. Re-run with APPLY=1 to apply."
fi
