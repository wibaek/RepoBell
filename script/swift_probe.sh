#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
CACHE_DIR="$ROOT_DIR/.build/SwiftModuleCache"

mkdir -p "$CACHE_DIR"
PROBE="$(mktemp "$ROOT_DIR/.build/probe.XXXXXXXX")"
trap 'rm -f "$PROBE"' EXIT

for source in "$@"; do
    cat < "$source" >> "$PROBE"
    printf '\n' >> "$PROBE"
done
cat >> "$PROBE"

xcrun swift -module-cache-path "$CACHE_DIR" - < "$PROBE"
