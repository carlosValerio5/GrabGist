#!/bin/zsh
# Regenerates the README product shots in assets/.
#
#   scripts/readme-shots.sh
#
# Opens each screen of a debug build with sample data (-GrabGistPreview), captures
# only that window (never the desktop or menu bar), then stages the captures on a
# studio backdrop with scripts/readme-compose.swift. Needs Screen Recording
# permission for your terminal, and works best with a Retina display attached.
set -euo pipefail

cd "$(dirname "$0")/.."
swift build --product GrabGistApp >/dev/null
APP="$(swift build --show-bin-path)/GrabGistApp"
RAW="$(mktemp -d -t grabgist-shots)"
trap 'rm -rf "$RAW"' EXIT
COMPOSE=(swift scripts/readme-compose.swift)

# capture <preview> <output name> <which: largest|toast> <shadow: yes|no>
capture() {
    "$APP" -GrabGistPreview "$1" >/dev/null 2>&1 &
    local pid=$!
    sleep 2.5
    local id
    id="$("${COMPOSE[@]}" window GrabGistApp "$3")"
    if [[ -z "$id" ]]; then
        echo "no window for preview $1" >&2
        kill "$pid"
        exit 1
    fi
    if [[ "$4" == yes ]]; then
        screencapture -x -l "$id" "$RAW/$2.png"
    else
        screencapture -x -o -l "$id" "$RAW/$2.png"
    fi
    kill "$pid"
    sleep 0.5
    echo "captured $2 ($(sips -g pixelWidth "$RAW/$2.png" | awk '/pixelWidth/ {print $2}') px wide)"
}

capture general main largest yes
capture result-markdown result largest yes
capture menu menu largest no
capture toast-hold toast toast no

mkdir -p assets
"${COMPOSE[@]}" compose "$RAW" assets
# 2000 px is still over twice the width GitHub shows them at, and keeps files small.
for shot in assets/hero.png assets/shot-*.png; do sips -Z 2000 "$shot" >/dev/null; done
ls -lh assets/*.png | awk '{print $5, $9}'
