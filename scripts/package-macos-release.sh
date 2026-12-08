#!/usr/bin/env bash
# Builds a signed universal (arm64 + x86_64) native Gaze.app and packs it into
# a dmg + zip for GitHub Releases.
#
#   scripts/package-macos-release.sh 0.4.0
#   APPLE_SIGNING_IDENTITY="-" scripts/package-macos-release.sh 0.4.0
#
# Used by .github/workflows/release.yml. Without a signing identity the app is
# ad-hoc signed: Homebrew installs carry no quarantine attribute, so it launches
# normally; a dmg downloaded through a browser needs right-click -> Open or
# `xattr -dr com.apple.quarantine /Applications/Gaze.app`.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${1:-}"
if [[ -z "$VERSION" ]]; then
    echo "usage: scripts/package-macos-release.sh <version>" >&2
    exit 1
fi
VERSION="${VERSION#v}"

# Resolve a local code-signing identity without committing any identity name.
# Order: GAZE_SIGN_IDENTITY -> MACOS_SIGN_IDENTITY -> APPLE_SIGNING_IDENTITY ->
# ~/.config/macos-codesign/identity -> ad-hoc "-". CI passes APPLE_SIGNING_IDENTITY="-".
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"
resolve_sign_identity() {
    local cand="${GAZE_SIGN_IDENTITY:-${MACOS_SIGN_IDENTITY:-${APPLE_SIGNING_IDENTITY:-}}}"
    if [[ -z "$cand" && -f "${HOME}/.config/macos-codesign/identity" ]]; then
        cand="$(sed -n '1p' "${HOME}/.config/macos-codesign/identity" | sed 's/\r$//')"
    fi
    if [[ "$cand" == "-" ]]; then
        echo "-"
        return 0
    fi
    if [[ -n "$cand" ]] && security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -Fq "\"${cand}\""; then
        echo "$cand"
        return 0
    fi
    echo "-"
}
IDENTITY="$(resolve_sign_identity)"
BUILD_NUMBER="${GAZE_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
OUT_DIR="${GAZE_DIST_DIR:-artifacts}"
DERIVED_DATA="macos/build/release"
ENTITLEMENTS="macos/Gaze/Resources/Gaze.entitlements"
DMG="${OUT_DIR}/gaze_${VERSION}_darwin_universal.dmg"
ZIP="${OUT_DIR}/gaze_${VERSION}_darwin_universal.zip"

if command -v xcodegen >/dev/null; then
    echo "==> Generating macos/Gaze.xcodeproj from macos/project.yml"
    (cd macos && xcodegen generate)
fi

echo "==> Building Gaze ${VERSION} (${BUILD_NUMBER}) universal release"
xcodebuild build \
    -project macos/Gaze.xcodeproj \
    -scheme Gaze \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS="arm64 x86_64" \
    ONLY_ACTIVE_ARCH=NO \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    CODE_SIGNING_ALLOWED=NO \
    -quiet

APP="${DERIVED_DATA}/Build/Products/Release/Gaze.app"
[[ -d "$APP" ]] || { echo "missing ${APP}" >&2; exit 1; }

ARCHS_BUILT="$(lipo -archs "$APP/Contents/MacOS/Gaze")"
case "$ARCHS_BUILT" in
    *arm64*x86_64*|*x86_64*arm64*) ;;
    *) echo "expected a universal binary, got: ${ARCHS_BUILT}" >&2; exit 1 ;;
esac

echo "==> Signing with identity: ${IDENTITY}"
codesign --force --deep --options runtime --timestamp=none \
    --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"

echo "==> Packing dmg and zip"
mkdir -p "$OUT_DIR"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
ditto "$APP" "${STAGING}/Gaze.app"
ln -s /Applications "${STAGING}/Applications"
rm -f "$DMG" "$ZIP"
hdiutil create -quiet -volname "Gaze" -srcfolder "$STAGING" -ov -format UDZO "$DMG"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

(
    cd "$OUT_DIR"
    shasum -a 256 "gaze_${VERSION}_darwin_universal.dmg" "gaze_${VERSION}_darwin_universal.zip" \
        > SHA256SUMS-darwin.txt
    cat SHA256SUMS-darwin.txt
)
