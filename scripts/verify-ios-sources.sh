#!/usr/bin/env bash
# Static checks that work without Xcode (useful on machines without an iOS SDK).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "==> Shell syntax"
bash -n scripts/build-ios-ipa.sh
bash -n scripts/export-signed-ipa.sh

echo "==> Plists and project"
plutil -lint ios/Wordbook/Wordbook.xcodeproj/project.pbxproj
plutil -lint ios/Wordbook/Wordbook/Info.plist
plutil -lint ios/Signing/exportOptions-development.plist
plutil -lint ios/Signing/exportOptions-ad-hoc.plist
xmllint --noout ios/Wordbook/Wordbook.xcodeproj/xcshareddata/xcschemes/Wordbook.xcscheme
python3 -c 'import json, glob; [json.load(open(f)) for f in glob.glob("ios/Wordbook/Wordbook/Assets.xcassets/**/*.json", recursive=True)]'

echo "==> Swift syntax"
swiftc -parse ios/Wordbook/Wordbook/*.swift

echo "==> Swift type check (non-UI sources, host SDK)"
swiftc -typecheck \
  ios/Wordbook/Wordbook/SQLiteDatabase.swift \
  ios/Wordbook/Wordbook/Models.swift \
  ios/Wordbook/Wordbook/WordbookStore.swift \
  ios/Wordbook/Wordbook/TranslationService.swift

echo "==> Workflow YAML"
ruby -e 'require "yaml"; YAML.load_file(".github/workflows/ios-sidestore.yml")'

echo "All static checks passed. Full compile and IPA packaging require macOS + Xcode (CI job)."
