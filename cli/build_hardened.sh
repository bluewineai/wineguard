#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
echo "Building hardened Wineguard binary (CGO_ENABLED=0)..."
export CGO_ENABLED=0

if command -v garble >/dev/null 2>&1; then
  echo "Detected garble — building obfuscated binary..."
  garble -literals -tiny build -trimpath -ldflags="-s -w" -o wineguard ./cmd/wineguard
else
  echo "garble not found — building stripped Go binary..."
  go build -trimpath -ldflags="-s -w" -o wineguard ./cmd/wineguard
fi

ls -lh wineguard
echo "Done: ./wineguard"
