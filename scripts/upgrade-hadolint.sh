#!/usr/bin/env bash
# Upgrade the hadolint version + per-arch SHAs in the Dockerfile.
#
# Usage:
#   scripts/upgrade-hadolint.sh            # dry-run to latest release
#   VERSION=v2.15.1 scripts/upgrade-hadolint.sh
#   VERSION=2.15.1 scripts/upgrade-hadolint.sh   # "v" is normalized in
#   VERSION=v2.15.1 APPLY=1 scripts/upgrade-hadolint.sh   # write changes
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"
require_exists curl awk

DOCKERFILE="$REPO_ROOT/Dockerfile"
CURRENT="$(sed -nE 's#.*hadolint/hadolint/releases/download/(v[0-9.]+)/.*#\1#p' "$DOCKERFILE" | head -1)"
TARGET="${VERSION:-}"
[[ "$TARGET" != v* ]] && TARGET="v${TARGET}"

if [[ -z "$TARGET" || "$TARGET" == "v" ]]; then
  log "resolving latest hadolint release..."
  TARGET="$(curl -fsSL -o /dev/null -w '%{url_effective}' \
    https://github.com/hadolint/hadolint/releases/latest \
    | sed 's#.*/tag/##')" \
    || die "could not resolve latest hadolint release"
fi

if [[ "$TARGET" == "$CURRENT" ]]; then
  log "hadolint is already at $CURRENT — nothing to do."
  exit 0
fi

log "hadolint: $CURRENT -> $TARGET"

SUMS="$(mktemp)"
PATCHED="$(mktemp)"
trap 'rm -f "$SUMS" "$PATCHED"' EXIT

http_get "https://github.com/hadolint/hadolint/releases/download/${TARGET}/checksums.sha256" > "$SUMS" \
  || die "hadolint $TARGET not found (or checksums.sha256 fetch failed)"

X86_SHA="$(grep 'hadolint-linux-x86_64' "$SUMS" | awk '{print $1}' | head -1)"
ARM64_SHA="$(grep 'hadolint-linux-arm64' "$SUMS" | awk '{print $1}' | head -1)"
[[ -n "$X86_SHA" && -n "$ARM64_SHA" ]] || die "could not find linux x86_64/arm64 SHAs for $TARGET"

python3 - "$DOCKERFILE" "$PATCHED" "$TARGET" "$X86_SHA" "$ARM64_SHA" <<'PY'
import re, sys
src, dst, ver, x86, arm64 = sys.argv[1:6]
with open(src) as f:
    content = f.read()
new = re.sub(r'(hadolint/hadolint/releases/download/)v[^/]+(/hadolint-linux-)',
             r'\g<1>' + ver + r'\g<2>', content)
new = re.sub(r'(HADOLINT_ARCH=x86_64; HADOLINT_SHA=)[0-9a-f]+', r'\g<1>' + x86, new)
new = re.sub(r'(HADOLINT_ARCH=arm64;\s+HADOLINT_SHA=)[0-9a-f]+', r'\g<1>' + arm64, new)
with open(dst, 'w') as f:
    f.write(new)
PY

if cmp -s "$DOCKERFILE" "$PATCHED"; then
  die "no changes produced — the Dockerfile pattern may have drifted; check HADOLINT_ARCH/SHA lines"
fi

diff -u --label "Dockerfile (current)" --label "Dockerfile (proposed)" "$DOCKERFILE" "$PATCHED" || true

if [[ "${APPLY:-}" == "1" ]]; then
  cp "$PATCHED" "$DOCKERFILE"
  grep -q "download/${TARGET}/hadolint-linux" "$DOCKERFILE" || die "verification failed (hadolint version)"
  grep -q "HADOLINT_SHA=$X86_SHA" "$DOCKERFILE" || die "verification failed (x86_64 SHA)"
  grep -q "HADOLINT_SHA=$ARM64_SHA" "$DOCKERFILE" || die "verification failed (arm64 SHA)"
  log "updated $DOCKERFILE -> hadolint $TARGET"
else
  log "dry-run: no changes written. Re-run with APPLY=1 to apply."
fi
