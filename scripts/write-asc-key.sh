#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Writes ASC_PRIVATE_KEY_RAW (raw PEM or base64-encoded PEM) to <out_path> with 0600 permissions.
set -euo pipefail

out="${1:-}"
if [[ -z "$out" ]]; then
  echo "usage: $0 <out_path>" >&2
  exit 1
fi

raw="${ASC_PRIVATE_KEY_RAW:-}"
if [[ -z "$raw" ]]; then
  echo "error: ASC_PRIVATE_KEY_RAW is empty or unset" >&2
  exit 1
fi

mkdir -p "$(dirname "$out")"
tmp="$(mktemp "${out}.XXXXXX")"
cleanup() {
  rm -f "$tmp"
}
trap cleanup EXIT

if [[ "$raw" == *"-----BEGIN PRIVATE KEY-----"* ]]; then
  printf '%s\n' "$raw" > "$tmp"
else
  compact="$(printf '%s' "$raw" | tr -d '[:space:]')"
  if ! printf '%s' "$compact" | base64 --decode > "$tmp" 2>/dev/null \
    && ! printf '%s' "$compact" | base64 -d > "$tmp" 2>/dev/null \
    && ! printf '%s' "$compact" | base64 -D > "$tmp" 2>/dev/null; then
    echo "error: ASC_PRIVATE_KEY_RAW is neither a PEM private key nor valid base64" >&2
    exit 1
  fi
fi

if ! grep -q '^-----BEGIN PRIVATE KEY-----$' "$tmp" || ! grep -q '^-----END PRIVATE KEY-----$' "$tmp"; then
  echo "error: decoded ASC private key is missing PEM BEGIN/END PRIVATE KEY markers" >&2
  exit 1
fi

chmod 600 "$tmp"
mv -f "$tmp" "$out"
trap - EXIT
