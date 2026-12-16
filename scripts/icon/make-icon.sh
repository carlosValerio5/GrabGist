#!/bin/zsh
# Renders the app icon and builds assets/icon/AppIcon.icns (used by scripts/build-app.sh).
#
#   scripts/icon/make-icon.sh            the chosen icon: Gist Drop (concept D, variant 5)
#   scripts/icon/make-icon.sh C 5        any other concept from render-icon.swift
#   scripts/icon/make-icon.sh --sheets   also redraw the exploration sheets in assets/icon/
set -euo pipefail

cd "$(dirname "$0")/../.."
SHEETS=false
if [[ "${1:-}" == "--sheets" ]]; then SHEETS=true; shift; fi
CONCEPT="${1:-D}"
VARIANT="${2:-5}"

WORK="$(mktemp -d -t grabgist-icon)"
trap 'rm -rf "$WORK"' EXIT
swiftc -O scripts/icon/render-icon.swift -o "$WORK/render-icon"

mkdir -p assets/icon
"$WORK/render-icon" iconset "$CONCEPT" "$VARIANT" "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o assets/icon/AppIcon.icns
"$WORK/render-icon" png "$CONCEPT" "$VARIANT" 1024 assets/icon/icon-1024.png

if $SHEETS; then
    "$WORK/render-icon" sheet assets/icon/round-1.png A1 B1 C1 D1 E1 F1
    "$WORK/render-icon" sheet assets/icon/round-2.png C2 C3 C4 D2 D3 D4
    "$WORK/render-icon" sheet assets/icon/round-3.png D5 C5
fi
echo "Built assets/icon/AppIcon.icns ($CONCEPT$VARIANT)"
