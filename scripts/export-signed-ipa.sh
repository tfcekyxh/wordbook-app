#!/usr/bin/env bash
# Optional: re-export the archive with a real signing certificate/profile.
# Used by CI when SIGNING_* secrets are configured. SideStore does NOT need this.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCHIVE_PATH="${ARCHIVE_PATH:-$ROOT/ios/build/Wordbook.xcarchive}"
OUTPUT_DIR="${OUTPUT_DIR:-$ROOT/ios/build/output/signed}"
BUNDLE_ID="${BUNDLE_ID:-com.tfcekyxh.wordbook}"
TEAM_ID="${TEAM_ID:-}"
PROFILE_PATH="${PROFILE_PATH:-}"
EXPORT_OPTIONS="${EXPORT_OPTIONS:-$ROOT/ios/Signing/exportOptions-development.plist}"

if [[ -z "$TEAM_ID" || -z "$PROFILE_PATH" ]]; then
  echo "error: TEAM_ID and PROFILE_PATH are required" >&2
  exit 1
fi

mkdir -p "$OUTPUT_DIR"
PATCHED_OPTIONS="$OUTPUT_DIR/exportOptions.plist"
cp "$EXPORT_OPTIONS" "$PATCHED_OPTIONS"

PROFILE_NAME="$(python3 - "$PROFILE_PATH" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "rb") as handle:
    data = handle.read()
start = data.find(b"<?xml")
end = data.find(b"</plist>")
if start == -1 or end == -1:
    raise SystemExit("unable to read provisioning profile plist")
info = plistlib.loads(data[start:end + len(b"</plist>")])
print(info.get("Name", ""))
PY
)"

if [[ -z "$PROFILE_NAME" ]]; then
  echo "error: provisioning profile has no Name" >&2
  exit 1
fi

python3 - "$PATCHED_OPTIONS" "$BUNDLE_ID" "$TEAM_ID" "$PROFILE_NAME" <<'PY'
import plistlib
import sys

path, bundle_id, team_id, profile_name = sys.argv[1:5]
with open(path, "rb") as handle:
    options = plistlib.load(handle)
options["teamID"] = team_id
options["provisioningProfiles"] = {bundle_id: profile_name}
with open(path, "wb") as handle:
    plistlib.dump(options, handle)
PY

echo "==> Export signed IPA (profile: $PROFILE_NAME)"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$OUTPUT_DIR" \
  -exportOptionsPlist "$PATCHED_OPTIONS"

for ipa in "$OUTPUT_DIR"/*.ipa; do
  name="$(basename "$ipa")"
  (cd "$OUTPUT_DIR" && shasum -a 256 "$name" > "$name.sha256")
  echo "==> Signed IPA ready: $ipa"
done
