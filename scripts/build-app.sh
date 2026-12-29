#!/bin/sh
# Builds build/Hush.app for this Mac.
# Set HUSH_SIGN_IDENTITY to a code signing certificate to keep macOS permissions across rebuilds.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product Hush
bin="$(swift build -c release --show-bin-path)/Hush"
app=build/Hush.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/Hush"
cp scripts/Info.plist "$app/Contents/Info.plist"
codesign --force --sign "${HUSH_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
