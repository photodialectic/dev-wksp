#!/usr/bin/env bash
# Upgrade the Node.js version + per-arch SHAs in the Dockerfile.
#
# Usage:
#   scripts/upgrade-node.sh            # dry-run to latest stable
#   VERSION=26.14.0 scripts/upgrade-node.sh
#   VERSION=26.14.0 APPLY=1 scripts/upgrade-node.sh   # write changes
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
require_exists curl python3

DOCKERFILE="$REPO_ROOT/Dockerfile"
CURRENT="$(awk '/^ARG NODE_VERSION=/{sub(/^ARG NODE_VERSION=/,"");print}' "$DOCKERFILE")"
TARGET="${VERSION:-}"

if [[ -z "$TARGET" ]]; then
  log "resolving latest stable Node.js release..."
  TARGET="$(http_get https://nodejs.org/dist/index.json \
    | python3 -c 'import json,sys,re; d=json.load(sys.stdin); print(next(v["version"] for v in d if re.fullmatch(r"v\d+\.\d+\.\d+", v["version"])))')" \
    || die "could not resolve Node.js version from index.json"
fi

TARGET="${TARGET#v}"   # normalize: accept "v26.14.0" or "26.14.0"

if [[ "$TARGET" == "$CURRENT" ]]; then
  log "Node.js is already at v$CURRENT — nothing to do."
  exit 0
fi

log "Node.js: v$CURRENT -> v$TARGET"

SHASUMS="$(mktemp)"
PATCHED="$(mktemp)"
trap 'rm -f "$SHASUMS" "$PATCHED"' EXIT

http_get "https://nodejs.org/dist/v${TARGET}/SHASUMS256.txt" > "$SHASUMS" \
  || die "v$TARGET not found on nodejs.org (or SHASUMS256.txt fetch failed)"

X64_SHA="$(awk '$2 ~ /node-v.*-linux-x64\.tar\.xz$/ {print $1}' "$SHASUMS")"
ARM64_SHA="$(awk '$2 ~ /node-v.*-linux-arm64\.tar\.xz$/ {print $1}' "$SHASUMS")"
[[ -n "$X64_SHA" && -n "$ARM64_SHA" ]] || die "could not find linux-x64/arm64 SHAs for v$TARGET"

python3 - "$DOCKERFILE" "$PATCHED" "$TARGET" "$X64_SHA" "$ARM64_SHA" <<'PY'
import re, sys
src, dst, ver, x64, arm64 = sys.argv[1:6]
with open(src) as f:
    content = f.read()
new = re.sub(r'^ARG NODE_VERSION=.*$', f'ARG NODE_VERSION={ver}', content, flags=re.M)
new = re.sub(r'(NODE_ARCH=x64;\s+NODE_SHA=)[0-9a-f]+', r'\g<1>' + x64, new)
new = re.sub(r'(NODE_ARCH=arm64;\s+NODE_SHA=)[0-9a-f]+', r'\g<1>' + arm64, new)
with open(dst, 'w') as f:
    f.write(new)
PY

if cmp -s "$DOCKERFILE" "$PATCHED"; then
  die "no changes produced — the Dockerfile pattern may have drifted; check NODE_SHA lines"
fi

diff -u --label "Dockerfile (current)" --label "Dockerfile (proposed)" "$DOCKERFILE" "$PATCHED" || true

if [[ "${APPLY:-}" == "1" ]]; then
  cp "$PATCHED" "$DOCKERFILE"
  grep -q "ARG NODE_VERSION=$TARGET" "$DOCKERFILE" || die "verification failed (ARG NODE_VERSION)"
  grep -q "NODE_SHA=$X64_SHA" "$DOCKERFILE" || die "verification failed (x64 SHA)"
  grep -q "NODE_SHA=$ARM64_SHA" "$DOCKERFILE" || die "verification failed (arm64 SHA)"
  log "updated $DOCKERFILE -> Node.js v$TARGET"
else
  log "dry-run: no changes written. Re-run with APPLY=1 to apply."
fi
