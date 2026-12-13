#!/bin/zsh
# Puts the menu panel on screen with sample values (debug build) and saves a screenshot of it.
#   scripts/preview-menu.sh [light|dark] [connected|waiting|failed|away] [output.png]
set -euo pipefail
ROOT="${0:A:h:h}"
cd "$ROOT"
MODE="${1:-light}"; KIND="${2:-connected}"; OUT="${3:-menu-$MODE.png}"

swift build >/dev/null
"$ROOT/scripts/stamp-sdk.sh" .build/debug/BudsSwitchMac >/dev/null
INFO="$(mktemp)"
.build/debug/BudsSwitchMac --show-menu "$MODE" "$KIND" 4 > "$INFO" &
for _ in {1..20}; do grep -q rect "$INFO" && break; /bin/sleep 0.3; done
/bin/sleep 1.5
screencapture -x -R "$(awk '{print $5}' "$INFO")" "$OUT"
wait
rm -f "$INFO"
echo "saved $OUT"
