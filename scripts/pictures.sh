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
ls -la docs/images
