#!/bin/bash
#
# archive-and-upload.sh
#
# Builds a Release archive of the Luce app, manually packages it into a
# Distribution-signed .ipa, and opens it in Transporter for App Store /
# TestFlight upload.
#
# Why not `xcodebuild -exportArchive`?
#   On macOS 26+ Apple replaced /usr/bin/rsync with openrsync 3.4.x, which
#   advertises the legacy `-E` / `--extended-attributes` flag in its usage
#   line but rejects it on the receiver side of the rsync protocol. Xcode's
#   `IDEDistributionCreateIPAStep` calls `/usr/bin/rsync -8aPhhE …` — the
#   whole exportArchive pipeline therefore fails with
#       rsync: on remote machine: --extended-attributes: unknown option
#   even though codesigning of the Distribution payload completes
#   successfully one step earlier.
#
#   This script does the codesign + IPA zip steps ourselves and skips
#   rsync entirely. The archive itself is produced by stock `xcodebuild
#   archive` — that path doesn't go through the broken rsync.
#
# Usage: scripts/archive-and-upload.sh
#
# Requirements: Transporter.app (free, Mac App Store).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TEAM_ID="NP94WB3P75"
SCHEME="Luce"
BUNDLE_ID="studio.aemi.Luce"
WORK_DIR="$(mktemp -d -t luce-archive)"
ARCHIVE_PATH="$WORK_DIR/Luce.xcarchive"
IPA_DIR="$WORK_DIR/ipa"
IPA_PATH="$IPA_DIR/Luce.ipa"

echo "[1/5] xcodebuild archive → $ARCHIVE_PATH"
xcodebuild archive \
    -project "$PROJECT_ROOT/Luce.xcodeproj" \
    -scheme "$SCHEME" \
    -destination 'generic/platform=iOS' \
    -archivePath "$ARCHIVE_PATH" \
    -configuration Release \
    -skipMacroValidation \
    -allowProvisioningUpdates \
    | tail -5

# The Distribution signing identity. Pulled from the keychain by name so
# we don't have to hardcode a SHA fingerprint that rotates with renewal.
DIST_IDENTITY="$(security find-identity -v -p codesigning | \
    grep -E 'Apple Distribution|iPhone Distribution' | head -1 | \
    awk '{print $2}')"

if [[ -z "$DIST_IDENTITY" ]]; then
    echo "ERROR: no Apple Distribution / iPhone Distribution identity in keychain." >&2
    echo "Add a Distribution certificate via Xcode > Settings > Accounts > Manage Certificates." >&2
    exit 1
fi

echo "[2/5] Distribution identity: $DIST_IDENTITY"

# Locate a Distribution provisioning profile that matches the bundle id.
# Xcode's automatic signing keeps these in ~/Library/MobileDevice/...
PROFILE_DIR="$HOME/Library/MobileDevice/Provisioning Profiles"
PROFILE_PATH=""
for profile in "$PROFILE_DIR"/*.mobileprovision; do
    [[ -f "$profile" ]] || continue
    plist="$(security cms -D -i "$profile" 2>/dev/null || true)"
    [[ -z "$plist" ]] && continue
    name="$(echo "$plist" | plutil -extract Name raw - 2>/dev/null || true)"
    app_id="$(echo "$plist" | plutil -extract Entitlements.application-identifier raw - 2>/dev/null || true)"
    has_devices="$(echo "$plist" | plutil -extract ProvisionedDevices xml1 -o - - 2>/dev/null || true)"
    # Distribution profile = matches our bundle id AND no per-device list.
    if [[ "$app_id" == "$TEAM_ID.$BUNDLE_ID" ]] && [[ -z "$has_devices" ]]; then
        PROFILE_PATH="$profile"
        echo "[3/5] Distribution profile: $name"
        break
    fi
done

if [[ -z "$PROFILE_PATH" ]]; then
    echo "ERROR: no Distribution provisioning profile for $BUNDLE_ID found." >&2
    echo "Open Xcode and let automatic signing fetch one (Product > Archive once)." >&2
    exit 1
fi

# Stage the .app, swap in the Distribution profile, re-sign with the
# Distribution identity using App Store entitlements.
mkdir -p "$IPA_DIR/Payload"
cp -R "$ARCHIVE_PATH/Products/Applications/Luce.app" "$IPA_DIR/Payload/"
APP_PATH="$IPA_DIR/Payload/Luce.app"

cp "$PROFILE_PATH" "$APP_PATH/embedded.mobileprovision"

ENTITLEMENTS="$IPA_DIR/Distribution.entitlements"
cat > "$ENTITLEMENTS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>application-identifier</key>
    <string>$TEAM_ID.$BUNDLE_ID</string>
    <key>com.apple.developer.team-identifier</key>
    <string>$TEAM_ID</string>
    <key>get-task-allow</key>
    <false/>
    <key>beta-reports-active</key>
    <true/>
</dict>
</plist>
EOF

echo "[4/5] Re-signing with Distribution identity"
codesign --force \
    --sign "$DIST_IDENTITY" \
    --entitlements "$ENTITLEMENTS" \
    --preserve-metadata=identifier,flags,runtime,launch-constraints,library-constraints \
    --generate-entitlement-der \
    --strip-disallowed-xattrs \
    "$APP_PATH"

codesign --verify --deep --strict --verbose=1 "$APP_PATH"

# Zip into the IPA layout (Payload/ at the root).
( cd "$IPA_DIR" && /usr/bin/zip -qry "$(basename "$IPA_PATH")" Payload )

echo "[5/5] IPA: $IPA_PATH"
echo ""
echo "Opening in Transporter for App Store / TestFlight upload."
echo "Sign in with your Apple ID, then click 'Deliver'."

open -a Transporter "$IPA_PATH"
