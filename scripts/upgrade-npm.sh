#!/usr/bin/env bash
# Upgrade pinned global npm packages in package.json.
#
# Every dependency is an exact "name": "version" pin. Latest is read from the
# npm registry's /latest dist-tag and only bumped pins are rewritten (all other
# package.json fields, key order, and formatting are preserved).
#
# Usage:
#   scripts/upgrade-npm.sh            # dry-run: show what WOULD change
#   scripts/upgrade-npm.sh APPLY=1    # bump pins to latest
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
require_exists python3

PKG="$REPO_ROOT/package.json"

log "checking npm dependency updates..."
PATCHED="$(mktemp)"
trap 'rm -f "$PATCHED"' EXIT

python3 - "$PKG" "$PATCHED" <<'PY'
import json, sys, urllib.request

pkg, dst = sys.argv[1:3]
data = json.load(open(pkg))
deps = data.get('dependencies', {})
changed = []
for name in deps:
    url = f'https://registry.npmjs.org/{name}/latest'
    try:
        with urllib.request.urlopen(url, timeout=60) as r:
            latest = json.load(r)['version']
    except Exception as e:
        print(f'  [warn] {name}: registry lookup failed ({e}) — skipping')
        continue
    if deps[name] != latest:
        changed.append((name, deps[name], latest))
        deps[name] = latest

if not changed:
    print('all npm dependencies already at their latest pins')
    sys.exit(0)

with open(dst, 'w') as f:
    f.write(json.dumps(data, indent=2) + '\n')

print('npm updates pending:')
for name, before, after in changed:
    print(f'  {name}: {before} -> {after}')
PY

[[ -s "$PATCHED" ]] || { log "npm dependencies are already up to date."; exit 0; }

diff -u --label "package.json (current)" --label "package.json (proposed)" "$PKG" "$PATCHED" || true

if [[ "${APPLY:-}" == "1" ]]; then
  cp "$PATCHED" "$PKG"
  log "updated $PKG"
else
  log "dry-run: no changes written. Re-run with APPLY=1 to apply."
fi
