#!/usr/bin/env bash
# Upgrade the tmux version + tarball SHA in the Dockerfile.
#
# tmux does not publish a checksums asset on its releases, so the SHA is
# computed by downloading the release tarball and hashing it locally.
#
# Usage:
#   scripts/upgrade-tmux.sh            # dry-run to latest release
#   VERSION=3.8 scripts/upgrade-tmux.sh
#   VERSION=3.8 APPLY=1 scripts/upgrade-tmux.sh   # write changes
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
require_exists curl python3

DOCKERFILE="$REPO_ROOT/Dockerfile"
CURRENT="$(awk '/^ARG TMUX_VERSION=/{sub(/^ARG TMUX_VERSION=/,"");print}' "$DOCKERFILE")"
TARGET="${VERSION:-}"

if [[ -z "$TARGET" ]]; then
  log "resolving latest tmux release..."
  TARGET="$(curl -fsSL -o /dev/null -w '%{url_effective}' \
    https://github.com/tmux/tmux/releases/latest \
    | sed 's#.*/tag/##')" \
    || die "could not resolve latest tmux release"
fi

if [[ "$TARGET" == "$CURRENT" ]]; then
  log "tmux is already at $CURRENT — nothing to do."
  exit 0
fi

log "tmux: $CURRENT -> $TARGET"

TARBALL="$(mktemp)"
PATCHED="$(mktemp)"
trap 'rm -f "$TARBALL" "$PATCHED"' EXIT

http_get "https://github.com/tmux/tmux/releases/download/${TARGET}/tmux-${TARGET}.tar.gz" > "$TARBALL" \
  || die "tmux $TARGET tarball not found (or fetch failed)"

TAR_SHA="$(sha256_of_file "$TARBALL")"

python3 - "$DOCKERFILE" "$PATCHED" "$TARGET" "$TAR_SHA" <<'PY'
import re, sys
src, dst, ver, sha = sys.argv[1:5]
with open(src) as f:
    content = f.read()
new = re.sub(r'^ARG TMUX_VERSION=.*$', 'ARG TMUX_VERSION=' + ver, content, flags=re.M)
new = re.sub(r'(echo ")[0-9a-f]{64}(  /tmp/tmux\.tar\.gz)', r'\g<1>' + sha + r'\g<2>', new)
with open(dst, 'w') as f:
    f.write(new)
PY

if cmp -s "$DOCKERFILE" "$PATCHED"; then
  die "no changes produced — the Dockerfile pattern may have drifted; check the tmux echo SHA line"
fi

diff -u --label "Dockerfile (current)" --label "Dockerfile (proposed)" "$DOCKERFILE" "$PATCHED" || true

if [[ "${APPLY:-}" == "1" ]]; then
  cp "$PATCHED" "$DOCKERFILE"
  grep -q "ARG TMUX_VERSION=$TARGET" "$DOCKERFILE" || die "verification failed (ARG TMUX_VERSION)"
  grep -q "echo \"$TAR_SHA" "$DOCKERFILE" || die "verification failed (tmux SHA)"
  log "updated $DOCKERFILE -> tmux $TARGET"
else
  log "dry-run: no changes written. Re-run with APPLY=1 to apply."
fi
