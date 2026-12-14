#!/usr/bin/env bash
# Build an unsigned, SideStore-ready IPA from the iOS Xcode project.
# Requires macOS with Xcode (iOS SDK). No Apple Developer account is needed:
# SideStore re-signs the IPA on the device with the user's Apple ID.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT/ios/Wordbook/Wordbook.xcodeproj"
SCHEME="Wordbook"
CONFIGURATION="${CONFIGURATION:-Release}"
OUTPUT_DIR="${1:-$ROOT/ios/build/output}"
ARCHIVE_PATH="${ARCHIVE_PATH:-$ROOT/ios/build/Wordbook.xcarchive}"
IPA_NAME="${IPA_NAME:-Wordbook-SideStore.ipa}"

if [[ ! -d "$PROJECT" ]]; then
  echo "error: Xcode project not found at $PROJECT" >&2
  exit 1
fi

command -v xcodebuild >/dev/null || { echo "error: xcodebuild not found (install Xcode)" >&2; exit 1; }

echo "==> Xcode: $(xcodebuild -version | tr '\n' ' ')"
mkdir -p "$ROOT/ios/build" "$OUTPUT_DIR"

EXTRA_SETTINGS=()
if [[ -n "${BUNDLE_IDENTIFIER:-}" ]]; then
  EXTRA_SETTINGS+=("PRODUCT_BUNDLE_IDENTIFIER=$BUNDLE_IDENTIFIER")
fi

echo "==> Archive (unsigned device build)"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE_PATH" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  "${EXTRA_SETTINGS[@]}" \
  archive

APP="$(find "$ARCHIVE_PATH/Products/Applications" -maxdepth 1 -type d -name '*.app' | head -n 1)"
if [[ -z "$APP" ]]; then
  echo "error: no .app found in archive" >&2
  exit 1
fi

echo "==> Package IPA"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
mkdir -p "$STAGING/Payload"
cp -R "$APP" "$STAGING/Payload/"

IPA="$OUTPUT_DIR/$IPA_NAME"
(cd "$STAGING" && zip -qry "$IPA" Payload)

echo "==> Verify"
plutil -lint "$APP/Info.plist"
BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw -o - "$APP/Info.plist")"
echo "Bundle ID: $BUNDLE_ID"
lipo -info "$APP/Wordbook"
unzip -t "$IPA" | tail -n 1
(cd "$OUTPUT_DIR" && shasum -a 256 "$IPA_NAME" | tee "$IPA_NAME.sha256")

echo "==> IPA ready: $IPA"
