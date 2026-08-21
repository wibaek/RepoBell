#!/usr/bin/env bash
set -euo pipefail

APP_NAME="RepoBell"
PROJECT_NAME="RepoBell.xcodeproj"
SCHEME="RepoBell"
SIGNING_IDENTITY="Developer ID Application: Wibaek Park (B8PKV4NW7H)"
TEAM_ID="B8PKV4NW7H"
NOTARY_PROFILE="RepoBellNotary"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
XCODEBUILD="$DEVELOPER_DIR/usr/bin/xcodebuild"
DIST_DIR="$ROOT_DIR/dist"
DRY_RUN=false

usage() {
    echo "usage: $0 [--dry-run]"
}

if [[ $# -gt 1 ]]; then
    usage >&2
    exit 2
fi

if [[ $# -eq 1 ]]; then
    case "$1" in
        --dry-run)
            DRY_RUN=true
            ;;
        *)
            usage >&2
            exit 2
            ;;
    esac
fi

if [[ ! -x "$XCODEBUILD" ]]; then
    echo "Xcode is required at /Applications/Xcode.app" >&2
    exit 1
fi

SIGNING_IDENTITIES="$(/usr/bin/security find-identity -p codesigning -v)"
if [[ "$SIGNING_IDENTITIES" != *"$SIGNING_IDENTITY"* ]]; then
    echo "Missing signing identity: $SIGNING_IDENTITY" >&2
    exit 1
fi

if [[ "$DRY_RUN" == false ]]; then
    if [[ -n "$(/usr/bin/git -C "$ROOT_DIR" status --porcelain)" ]]; then
        echo "Refusing to release from a dirty worktree" >&2
        exit 1
    fi

    DEVELOPER_DIR="$DEVELOPER_DIR" /usr/bin/xcrun notarytool history \
        --keychain-profile "$NOTARY_PROFILE" >/dev/null
fi

TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/repobell-release.XXXXXX")"
trap 'rm -rf "$TEMP_DIR"' EXIT

ARCHIVE_PATH="$TEMP_DIR/$APP_NAME.xcarchive"
DERIVED_DATA_DIR="$TEMP_DIR/DerivedData"
APP_BUNDLE="$ARCHIVE_PATH/Products/Applications/$APP_NAME.app"
SUBMISSION_ZIP="$TEMP_DIR/$APP_NAME-notarization.zip"

DEVELOPER_DIR="$DEVELOPER_DIR" "$XCODEBUILD" archive -quiet \
    -project "$ROOT_DIR/$PROJECT_NAME" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -derivedDataPath "$DERIVED_DATA_DIR" \
    -archivePath "$ARCHIVE_PATH"

/usr/bin/codesign --verify --deep --strict --verbose=4 "$APP_BUNDLE"

SIGNING_DETAILS="$(/usr/bin/codesign -dv --verbose=4 "$APP_BUNDLE" 2>&1)"
if [[ "$SIGNING_DETAILS" != *"Authority=$SIGNING_IDENTITY"* ]] || \
    [[ "$SIGNING_DETAILS" != *"TeamIdentifier=$TEAM_ID"* ]] || \
    [[ "$SIGNING_DETAILS" != *"flags=0x10000(runtime)"* ]] || \
    [[ "$SIGNING_DETAILS" != *"Timestamp="* ]]; then
    echo "Archive is missing required Developer ID signing properties" >&2
    exit 1
fi

ENTITLEMENTS="$(/usr/bin/codesign -d --entitlements :- "$APP_BUNDLE" 2>&1)"
if [[ "$ENTITLEMENTS" == *"com.apple.security.get-task-allow"* ]]; then
    echo "Archive contains the development-only get-task-allow entitlement" >&2
    exit 1
fi

ARCHITECTURES="$(DEVELOPER_DIR="$DEVELOPER_DIR" /usr/bin/xcrun lipo -archs "$APP_BUNDLE/Contents/MacOS/$APP_NAME")"
if [[ "$ARCHITECTURES" != *"arm64"* ]] || [[ "$ARCHITECTURES" != *"x86_64"* ]]; then
    echo "Archive must contain arm64 and x86_64 architectures" >&2
    exit 1
fi

/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$SUBMISSION_ZIP"

if [[ "$DRY_RUN" == true ]]; then
    echo "Dry run succeeded: signed universal archive and notarization ZIP verified"
    exit 0
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_BUNDLE/Contents/Info.plist")"
FINAL_NAME="$APP_NAME-$VERSION.zip"
FINAL_ZIP="$DIST_DIR/$FINAL_NAME"
CHECKSUM_PATH="$FINAL_ZIP.sha256"

if [[ -e "$FINAL_ZIP" ]] || [[ -e "$CHECKSUM_PATH" ]]; then
    echo "Release artifact already exists for version $VERSION" >&2
    exit 1
fi

DEVELOPER_DIR="$DEVELOPER_DIR" /usr/bin/xcrun notarytool submit "$SUBMISSION_ZIP" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait

DEVELOPER_DIR="$DEVELOPER_DIR" /usr/bin/xcrun stapler staple -v "$APP_BUNDLE"
DEVELOPER_DIR="$DEVELOPER_DIR" /usr/bin/xcrun stapler validate -v "$APP_BUNDLE"
/usr/sbin/spctl --assess --type execute --verbose=4 "$APP_BUNDLE"

PACKAGED_ZIP="$TEMP_DIR/$FINAL_NAME"
PACKAGED_CHECKSUM="$TEMP_DIR/$FINAL_NAME.sha256"
/bin/mkdir -p "$DIST_DIR"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$PACKAGED_ZIP"

CHECKSUM="$(/usr/bin/shasum -a 256 "$PACKAGED_ZIP" | /usr/bin/awk '{print $1}')"
printf '%s  %s\n' "$CHECKSUM" "$FINAL_NAME" >"$PACKAGED_CHECKSUM"
/bin/mv "$PACKAGED_ZIP" "$FINAL_ZIP"
/bin/mv "$PACKAGED_CHECKSUM" "$CHECKSUM_PATH"

echo "Release ready: $FINAL_ZIP"
echo "SHA-256: $CHECKSUM"
