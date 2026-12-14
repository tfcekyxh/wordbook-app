#!/usr/bin/env bash
# Host-side E2E: compile the real iOS Store/SQLite sources and run data-flow checks.
# No Xcode or simulator required.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${TMPDIR:-/tmp}/wordbook-store-e2e"
mkdir -p "$OUT"

swiftc \
  -parse-as-library \
  -O \
  "$ROOT/ios/Wordbook/Wordbook/Models.swift" \
  "$ROOT/ios/Wordbook/Wordbook/SQLiteDatabase.swift" \
  "$ROOT/ios/Wordbook/Wordbook/WordbookStore.swift" \
  "$ROOT/ios/Wordbook/Wordbook/TranslationService.swift" \
  "$ROOT/ios/Wordbook/StoreE2ETests/main.swift" \
  -o "$OUT/store-e2e"

"$OUT/store-e2e"
