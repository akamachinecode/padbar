#!/bin/bash
# Builds Padbar and installs it on this Mac, like the installer of the website does with a release.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh
PADBAR_APP="$PWD/build/Padbar.app" sh site/install.sh
