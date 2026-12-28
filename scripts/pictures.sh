#!/bin/bash
# Makes the pictures of the README and the website again, after changing how Padbar looks. They are
# taken on the screen, a Retina one if there is any, so the terminal needs the screen recording
# permission. Needs cwebp (brew install webp).
set -euo pipefail
cd "$(dirname "$0")/.."
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
PADBAR_PICTURES="$folder" swift test --filter WebsitePictures
sips --setProperty format jpeg --setProperty formatOptions 85 "$folder/link.png" --out docs/images/link.jpg >/dev/null
rm "$folder/link.png"
for picture in "$folder"/*.png; do cwebp -quiet -q 88 -alpha_q 100 "$picture" -o "docs/images/$(basename "$picture" .png).webp"; done
"$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool" assets/Padbar.icon --export-image \
  --output-file "$folder/icon.png" --platform macOS --rendition Default --width 256 --height 256 --scale 1
# It comes in 16 bits and Display P3: a quarter of the size is enough for a web page.
sips -m "/System/Library/ColorSync/Profiles/sRGB Profile.icc" "$folder/icon.png" >/dev/null
cwebp -quiet -lossless "$folder/icon.png" -o "$folder/icon.webp"
dwebp -quiet "$folder/icon.webp" -o docs/images/icon.png
ls -la docs/images
