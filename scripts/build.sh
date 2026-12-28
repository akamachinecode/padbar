#!/bin/bash
# Builds and signs build/Padbar.app. Needs Xcode 26 or later: the Command Line Tools do not include
# SwiftUI's macros.
#
# SIGN_IDENTITY picks the certificate. Without it, the Apple Development one of this Mac is used if
# there is one, and otherwise the app is signed ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

app=build/Padbar.app
version="$(tr -d '[:space:]' < version.txt)"

swift build -c release --product Padbar
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Padbar" "$app/Contents/MacOS/padbar"
cp -R Resources/en.lproj Resources/es.lproj "$app/Contents/Resources/"
# The icon opens in Icon Composer. This gives Assets.car, with its light, dark, clear and tinted
# versions, and Padbar.icns for the places that do not know about them.
xcrun actool assets/Padbar.icon --compile "$app/Contents/Resources" --app-icon Padbar --platform macosx \
  --minimum-deployment-target 26.0 --output-partial-info-plist build/icon.plist --errors --warnings >/dev/null
test -f "$app/Contents/Resources/Assets.car"
sed "s/VERSION/$version/" Resources/Info.plist > "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"

# macOS ties the permission to the signature. With a certificate it survives an update; signed ad hoc
# (-), every build counts as a new app and has to be allowed again.
identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
time=--timestamp=none
case "$identity" in "Developer ID"*) time=--timestamp ;; esac
codesign --force --options runtime "$time" --entitlements Resources/Padbar.entitlements --sign "${identity:--}" "$app"
codesign --verify --strict "$app"
echo "$app $version, signed $(if [ -n "$identity" ] && [ "$identity" != - ]; then echo "with a certificate"; else echo "ad hoc"; fi)"
