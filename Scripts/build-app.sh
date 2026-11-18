#!/bin/bash
# Builds build/Snowdrift.app. Needs only the Xcode Command Line Tools, not Xcode itself.
#
#   Scripts/build-app.sh              release build for this Mac's processor
#   Scripts/build-app.sh --universal  Apple silicon + Intel in one app
#   Scripts/build-app.sh --debug      unoptimised build
set -euo pipefail
cd "$(dirname "$0")/.."

NAME=Snowdrift
CONFIG=release
UNIVERSAL=0

for argument in "$@"; do
  case "$argument" in
    --universal) UNIVERSAL=1 ;;
    --debug) CONFIG=debug ;;
    *) echo "usage: $0 [--universal] [--debug]" >&2; exit 2 ;;
  esac
done

APP="build/$NAME.app"
STAGING="build/.staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"

if [[ $UNIVERSAL == 1 ]]; then
  SLICES=()
  for ARCH in arm64 x86_64; do
    TRIPLE="$ARCH-apple-macosx14.0"
    swift build -c "$CONFIG" --product "$NAME" --triple "$TRIPLE"
    # Both architectures build to the same path, so set each one aside before building the next.
    cp "$(swift build -c "$CONFIG" --triple "$TRIPLE" --show-bin-path)/$NAME" "$STAGING/$NAME-$ARCH"
    SLICES+=("$STAGING/$NAME-$ARCH")
  done
  lipo -create "${SLICES[@]}" -output "$STAGING/$NAME"
else
  swift build -c "$CONFIG" --product "$NAME"
  cp "$(swift build -c "$CONFIG" --show-bin-path)/$NAME" "$STAGING/$NAME"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Support/Info.plist "$APP/Contents/Info.plist"
mv "$STAGING/$NAME" "$APP/Contents/MacOS/$NAME"
rm -rf "$STAGING"

# The icon (drawn by Scripts/make-icon.swift) and the English and Arabic words.
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Support/Localization/*.lproj "$APP/Contents/Resources/"

# Ad-hoc signature: enough to run on this Mac. To give the app to other people, use
# Scripts/release.sh, which signs with a Developer ID and has Apple notarize the result.
codesign --force --sign - "$APP"

echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/$NAME"))"
