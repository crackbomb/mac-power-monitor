#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
app="$PWD/dist/MacPowerMonitor.app"
if [[ ! -d "$app" ]]; then ./build-app.sh; fi
/usr/bin/codesign --verify --strict --deep "$app"
/usr/bin/open "$app"
