#!/bin/bash
# Puts build/Padbar.app into the files of a release, in dist/.
#
# With NOTARY_KEY (a file), NOTARY_KEY_ID and NOTARY_ISSUER, and an app signed with a Developer ID,
# Apple notarizes it and macOS opens it without questions.
set -euo pipefail
cd "$(dirname "$0")/.."

app=build/Padbar.app
version="$(tr -d '[:space:]' < version.txt)"
dmg="dist/Padbar-$version.dmg"
zip="dist/Padbar-$version.zip"

rm -rf dist
mkdir -p dist
notarize() { xcrun notarytool submit "$1" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait; }

if [ -n "${NOTARY_KEY:-}" ]; then
  ditto -c -k --keepParent "$app" "$zip"
  notarize "$zip"
  xcrun stapler staple "$app"
  rm "$zip"
fi
ditto -c -k --keepParent "$app" "$zip"

folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
cp -R "$app" "$folder/"
ln -s /Applications "$folder/Applications"
# Now and then the disk is still busy with the previous one.
for try in 1 2 3; do
  if hdiutil create -quiet -volname Padbar -srcfolder "$folder" -format UDZO -ov "$dmg"; then break; fi
  [ "$try" -lt 3 ] || exit 1
  sleep 5
done
if [ -n "${NOTARY_KEY:-}" ]; then
  notarize "$dmg"
  xcrun stapler staple "$dmg"
fi

(cd dist && shasum -a 256 -- *.dmg *.zip > checksums.txt)
cat dist/checksums.txt
