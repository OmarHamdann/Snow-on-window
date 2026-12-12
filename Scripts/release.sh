#!/bin/bash
# Builds a copy of Snowdrift that other people's Macs will open without warnings:
# a universal app, signed with your Developer ID and notarized by Apple.
#
#   Scripts/release.sh --identity "Developer ID Application: Your Name (TEAMID)" --profile snowdrift-notary
#
# Options:
#   --identity NAME   The signing certificate, exactly as `security find-identity -v -p codesigning` prints it.
#   --profile NAME    The notarytool keychain profile holding your Apple ID credentials (see docs/developing.md).
#   --version X.Y.Z   Stamp this version into the app (default: the one in Support/Info.plist).
#   --skip-notarize   Stop after signing. The app runs on your Mac; other Macs will still warn about it.
#
# What you need first is in docs/developing.md under "Releasing".
set -euo pipefail
cd "$(dirname "$0")/.."

NAME=Snowdrift
IDENTITY=""
PROFILE=""
VERSION=""
NOTARIZE=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity) IDENTITY="${2:-}"; shift 2 ;;
    --profile) PROFILE="${2:-}"; shift 2 ;;
    --version) VERSION="${2:-}"; shift 2 ;;
    --skip-notarize) NOTARIZE=0; shift ;;
    *) echo "usage: $0 --identity NAME [--profile NAME] [--version X.Y.Z] [--skip-notarize]" >&2; exit 2 ;;
  esac
done

if [[ -z "$IDENTITY" ]]; then
  echo "error: --identity is required. Your certificates:" >&2
  security find-identity -v -p codesigning >&2 || true
  exit 2
fi
if [[ $NOTARIZE == 1 && -z "$PROFILE" ]]; then
  echo "error: --profile is required to notarize (or pass --skip-notarize)." >&2
  exit 2
fi

APP="build/$NAME.app"
PLIST="$APP/Contents/Info.plist"

echo "==> Building for Apple silicon and Intel"
Scripts/build-app.sh --universal

if [[ -n "$VERSION" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
  # A build number that only ever goes up.
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y%m%d%H%M)" "$PLIST"
fi
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"

echo "==> Signing as: $IDENTITY"
# The hardened runtime and a secure timestamp are both required for notarization.
# An ad-hoc identity ("-") cannot carry a timestamp; it is only useful for trying this script out.
SIGN_OPTIONS=(--force --options runtime)
[[ "$IDENTITY" != "-" ]] && SIGN_OPTIONS+=(--timestamp)
codesign "${SIGN_OPTIONS[@]}" --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

ZIP="build/$NAME-$VERSION.zip"
rm -f "$ZIP"

if [[ $NOTARIZE == 1 ]]; then
  echo "==> Sending to Apple to be notarized (this usually takes a few minutes)"
  UPLOAD="build/$NAME-upload.zip"
  rm -f "$UPLOAD"
  ditto -c -k --keepParent "$APP" "$UPLOAD"
  xcrun notarytool submit "$UPLOAD" --keychain-profile "$PROFILE" --wait
  rm -f "$UPLOAD"

  echo "==> Attaching Apple's ticket to the app"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  # What Gatekeeper will say on someone else's Mac.
  spctl --assess --type execute --verbose=2 "$APP"
fi

# Zip the finished app (after stapling, so the ticket travels with it).
ditto -c -k --keepParent "$APP" "$ZIP"

echo
if [[ $NOTARIZE == 1 ]]; then
  echo "Done: $ZIP is signed and notarized, ready to share."
else
  echo "Done: $ZIP is signed but NOT notarized. Other Macs will warn before opening it."
fi
