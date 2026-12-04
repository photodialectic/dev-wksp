#!/usr/bin/env bash
# Upgrade the Go version + per-arch SHAs in the Dockerfile.
#
# Usage:
#   scripts/upgrade-go.sh            # dry-run to latest stable
#   VERSION=1.28.1 scripts/upgrade-go.sh
#   VERSION=1.28.1 APPLY=1 scripts/upgrade-go.sh   # write changes
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
require_exists curl python3

DOCKERFILE="$REPO_ROOT/Dockerfile"
CURRENT="$(awk '/^ARG GO_VERSION=/{sub(/^ARG GO_VERSION=/,"");print}' "$DOCKERFILE")"
TARGET="${VERSION#go}"   # normalize: accept "go1.28.1" or "1.28.1"

JSON="$(mktemp)"
PATCHED="$(mktemp)"
trap 'rm -f "$JSON" "$PATCHED"' EXIT

if [[ -z "$TARGET" ]]; then
  log "resolving latest stable Go release..."
  http_get "https://go.dev/dl/?mode=json&include=all" > "$JSON" \
    || die "could not fetch go.dev download index"
  TARGET="$(python3 - "$JSON" <<'PY' || die "could not resolve Go version"
import json, sys
data = json.load(open(sys.argv[1]))
print(next(v['version'] for v in data if v.get('stable')))
PY
)"
fi

TARGET="${TARGET#go}"

if [[ "$TARGET" == "$CURRENT" ]]; then
  log "Go is already at go$CURRENT — nothing to do."
  exit 0
fi

log "Go: go$CURRENT -> go$TARGET"

# Re-fetch the index if we didn't already (VERSION was supplied directly).
if [[ ! -s "$JSON" ]]; then
  http_get "https://go.dev/dl/?mode=json&include=all" > "$JSON" \
    || die "could not fetch go.dev download index"
fi

# Emit two lines: amd64 SHA then arm64 SHA.
SHAS="$(python3 - "$JSON" "$TARGET" <<'PY' || die "go$TARGET not found on go.dev (or missing linux SHAs)"
import json, sys
data = json.load(open(sys.argv[1]))
target = sys.argv[2]
amd64 = arm64 = None
for v in data:
    if v['version'] == f'go{target}':
        for f in v['files']:
            if f['filename'] == f'go{target}.linux-amd64.tar.gz':
                amd64 = f['sha256']
            elif f['filename'] == f'go{target}.linux-arm64.tar.gz':
                arm64 = f['sha256']
if not (amd64 and arm64):
    sys.exit(1)
print(amd64)
print(arm64)
PY
)"
AMD64_SHA="$(sed -n 1p <<<"$SHAS")"
ARM64_SHA="$(sed -n 2p <<<"$SHAS")"

python3 - "$DOCKERFILE" "$PATCHED" "$TARGET" "$AMD64_SHA" "$ARM64_SHA" <<'PY'
import re, sys
src, dst, ver, amd64, arm64 = sys.argv[1:6]
with open(src) as f:
    content = f.read()
new = re.sub(r'^ARG GO_VERSION=.*$', f'ARG GO_VERSION={ver}', content, flags=re.M)
new = re.sub(r'(GOARCH=amd64; GO_SHA=)[0-9a-f]+', r'\g<1>' + amd64, new)
new = re.sub(r'(GOARCH=arm64; GO_SHA=)[0-9a-f]+', r'\g<1>' + arm64, new)
with open(dst, 'w') as f:
    f.write(new)
PY

if cmp -s "$DOCKERFILE" "$PATCHED"; then
  die "no changes produced — the Dockerfile pattern may have drifted; check GO_SHA lines"
fi

diff -u --label "Dockerfile (current)" --label "Dockerfile (proposed)" "$DOCKERFILE" "$PATCHED" || true

if [[ "${APPLY:-}" == "1" ]]; then
  cp "$PATCHED" "$DOCKERFILE"
  grep -q "ARG GO_VERSION=$TARGET" "$DOCKERFILE" || die "verification failed (ARG GO_VERSION)"
  grep -q "GO_SHA=$AMD64_SHA" "$DOCKERFILE" || die "verification failed (amd64 SHA)"
  grep -q "GO_SHA=$ARM64_SHA" "$DOCKERFILE" || die "verification failed (arm64 SHA)"
  log "updated $DOCKERFILE -> Go go$TARGET"
else
  log "dry-run: no changes written. Re-run with APPLY=1 to apply."
fi
