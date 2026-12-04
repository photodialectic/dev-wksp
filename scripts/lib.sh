#!/usr/bin/env bash
# Shared helpers for dev-wksp scripts. Sourced by the upgrade-* scripts.

log()  { printf '\033[1;34m[upgrade]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

# http_get <url> — print body to stdout, retrying; returns non-zero on failure.
http_get() {
  local url="$1" attempt
  for attempt in 1 2 3; do
    if curl -fsSL --retry 2 --max-time 60 "$url" 2>/dev/null; then
      return 0
    fi
    warn "fetch failed (attempt $attempt/3): $url"
    sleep 1
  done
  return 1
}

# require_exists <cmd>... — die if any command is missing.
require_exists() {
  local c
  for c in "$@"; do
    if ! command -v "$c" >/dev/null 2>&1; then
      die "missing required command: $c"
    fi
  done
}

# sha256_of_file <path> — print the SHA-256 hex digest of a file, using
# GNU sha256sum or BSD/macOS shasum -a 256, whichever is available.
sha256_of_file() {
  local path="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$path" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$path" | awk '{print $1}'
  else
    die "no sha256sum or shasum available"
  fi
}
