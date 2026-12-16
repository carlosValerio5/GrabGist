#!/bin/zsh
# Times text extraction per step.
#
#   scripts/bench.sh                    rendered sample page, raw + markdown, 5 runs each
#   scripts/bench.sh shot.png [runs]    your own screenshot
#
# The first accurate run of a newly built binary loads Apple Vision's model (~25 s);
# that is a one-time cost per binary path, shown as "cold" below.
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release --product grabgist >/dev/null
CLI="$(swift build -c release --show-bin-path)/grabgist"

IMAGE="${1:-}"
RUNS="${2:-5}"
if [[ -z "$IMAGE" ]]; then
    IMAGE="$(mktemp -t grabgist-bench).png"
    trap 'rm -f "$IMAGE"' EXIT
    "$CLI" sample "$IMAGE" "Quarterly report" "" \
        "Region	Revenue	Growth" "North	1,204	12%" "South	980	8%" "" \
        "• Revenue grew in every region" "• Costs stayed flat" >/dev/null
fi

echo "image: $IMAGE ($(sips -g pixelWidth -g pixelHeight "$IMAGE" | awk '/pixel/ {printf "%s ", $2}'))"
for mode in raw markdown; do
    for run in $(seq 1 "$RUNS"); do
        label="run $run"
        [[ $run == 1 ]] && label="first"
        printf "%-8s %-5s " "$mode" "$label"
        { "$CLI" extract "$IMAGE" -e vision -m "$mode" --timings >/dev/null; } 2>&1 | sed 's/^timings: //'
    done
done
printf "%-8s %-5s " "raw" "fast"
{ "$CLI" extract "$IMAGE" -e vision -m raw --fast --timings >/dev/null; } 2>&1 | sed 's/^timings: //'
