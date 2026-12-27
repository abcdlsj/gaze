#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"
DERIVED_DATA="macos/build/local"
ENTITLEMENTS="macos/Gaze/Resources/Gaze.entitlements"

# Pick a stable macOS Code Signing identity so TCC permissions (Screen Recording & Accessibility)
# persist across rebuilds.
resolve_sign_identity() {
  local cand="${GAZE_SIGN_IDENTITY:-${MACOS_SIGN_IDENTITY:-${APPLE_SIGNING_IDENTITY:-}}}"
  if [[ -z "$cand" && -f "${HOME}/.config/macos-codesign/identity" ]]; then
    cand="$(sed -n '1p' "${HOME}/.config/macos-codesign/identity" | sed 's/\r$//')"
  fi
  if [[ -z "$cand" ]]; then
    if security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -Fq '"abcdlsj Local Dev"'; then
      cand="abcdlsj Local Dev"
    fi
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
SIGN_ID="$(resolve_sign_identity)"

if command -v xcodegen >/dev/null; then
  (cd macos && xcodegen generate)
fi

xcodebuild build \
  -project macos/Gaze.xcodeproj \
  -scheme Gaze \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=NO \
  -quiet

APP="${DERIVED_DATA}/Build/Products/Release/Gaze.app"
[[ -d "$APP" ]] || { echo "missing ${APP}" >&2; exit 1; }

# Stop both the native Gaze binary and any legacy Tauri `gaze` binary.
pkill -x Gaze 2>/dev/null || true
pkill -x gaze 2>/dev/null || true
rm -rf /Applications/Gaze.app
ditto "$APP" /Applications/Gaze.app

if [[ "$SIGN_ID" != "-" ]]; then
  echo "Signing /Applications/Gaze.app with identity: $SIGN_ID"
  codesign --force --deep --options runtime --timestamp=none \
    --entitlements "$ENTITLEMENTS" --keychain "$KEYCHAIN" --sign "$SIGN_ID" /Applications/Gaze.app
else
  echo "No trusted local dev certificate found; using ad-hoc signing (-)."
  echo "Tip: run install.sh from abcdlsj/macos-codesign to trust 'abcdlsj Local Dev'."
  codesign --force --deep --options runtime --timestamp=none \
    --entitlements "$ENTITLEMENTS" --sign - /Applications/Gaze.app
fi

codesign --verify --deep --strict /Applications/Gaze.app
sleep 0.5
open /Applications/Gaze.app
echo "Installed and launched native /Applications/Gaze.app"
