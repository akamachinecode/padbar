#!/bin/sh
# Installs or updates Padbar:
#   curl -fsSL https://akamachinecode.github.io/padbar/install.sh | sh
# and removes it (your controls, in ~/.config/padbar, stay):
#   curl -fsSL https://akamachinecode.github.io/padbar/install.sh | sh -s -- --remove
#
# PADBAR_VERSION=v0.1.0 picks a release; PADBAR_INSTALL_DIR picks the folder (default: where Padbar
# is already, or /Applications); PADBAR_APP installs an app built on this Mac instead of a release.
# The download is checked against the release's checksums.txt.
set -eu

repo="akamachinecode/padbar"
id="io.github.akamachinecode.padbar"
tag="${PADBAR_VERSION:-}"
dir="${PADBAR_INSTALL_DIR:-}"
new="${PADBAR_APP:-}"

say() { printf '%s\n' "$*"; }
die() { printf 'padbar install: %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || die "Padbar is only for the Mac"

if [ -z "$dir" ]; then
  for folder in "$HOME/Applications" /Applications; do
    if [ -d "$folder/Padbar.app" ]; then dir="$folder"; fi
  done
fi
if [ -z "$dir" ]; then
  if [ -w /Applications ]; then dir=/Applications; else dir="$HOME/Applications"; fi
fi
app="$dir/Padbar.app"

# Asks it to close, and waits until it is gone.
stop() {
  pkill -f "/Padbar.app/Contents/MacOS/padbar$" 2>/dev/null || return 0
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -f "/Padbar.app/Contents/MacOS/padbar$" >/dev/null || return 0
    sleep 0.3
  done
}

forget_permissions() {
  tccutil reset Accessibility "$id" >/dev/null 2>&1 || true
  tccutil reset ScreenCapture "$id" >/dev/null 2>&1 || true
}

if [ "${1:-}" = --remove ]; then
  [ -d "$app" ] || die "there is no Padbar in $dir"
  "$app/Contents/MacOS/padbar" login off 2>/dev/null || true
  stop
  rm -rf "$app"
  forget_permissions
  say "Padbar is gone. Your controls are still in ~/.config/padbar, if you want to delete them too."
  exit 0
fi
[ $# -eq 0 ] || die "unknown option $1"

# A shell running through Rosetta says x86_64 on an Apple silicon Mac.
[ "$(uname -m)" = arm64 ] || [ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" = 1 ] || die "Padbar needs a Mac with Apple silicon"
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || die "Padbar needs macOS 26 or later; this is $(sw_vers -productVersion)"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

if [ -z "$new" ]; then
  if [ -z "$tag" ]; then
    # The page of the latest release is at the address of its tag. The API would do, but it has a limit.
    tag=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$repo/releases/latest" | sed -n 's|.*/releases/tag/||p')
    [ -n "$tag" ] || die "could not find the latest release"
  fi
  base="https://github.com/$repo/releases/download/$tag"
  say "Downloading Padbar $tag"
  curl -fsSL -o "$tmp/checksums.txt" "$base/checksums.txt" || die "download failed: $base/checksums.txt"
  # "checksum  file". The first release had its version in the name.
  zip=$(awk '$2 ~ /^Padbar[-.0-9]*zip$/ { print $2; exit }' "$tmp/checksums.txt")
  [ -n "$zip" ] || die "checksums.txt does not list the app"
  expected=$(awk -v f="$zip" '$2 == f { print $1 }' "$tmp/checksums.txt")
  curl -fsSL -o "$tmp/$zip" "$base/$zip" || die "download failed: $base/$zip"
  [ "$expected" = "$(shasum -a 256 "$tmp/$zip" | cut -d' ' -f1)" ] || die "checksum mismatch for $zip"
  say "Checksum OK"
  ditto -x -k "$tmp/$zip" "$tmp"
  new="$tmp/Padbar.app"
fi
codesign --verify --strict "$new" || die "the signature of $new is not valid"

# macOS remembers a permission together with the signature of the app. When it changes, the old
# permission still shows as on in System Settings but no longer works, so it has to go.
signature() { codesign -d -r- "$1" 2>/dev/null | sed -n 's/.*designated => //p'; }
changed=
if [ -d "$app" ] && [ "$(signature "$app")" != "$(signature "$new")" ]; then changed=1; fi

mkdir -p "$dir"
ditto "$new" "$tmp/ready/Padbar.app"
stop
rm -rf "$app"
mv "$tmp/ready/Padbar.app" "$app"
if [ -n "$changed" ]; then forget_permissions; fi
say "Installed $app"
open "$app"

say ""
if [ -n "$changed" ]; then say "This version has another signature, so macOS asks for the permission again."; fi
say "Follow the window that opens to allow Padbar, then hold the right ⌘ and touch the trackpad."
