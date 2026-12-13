#!/bin/bash
# Boots an iPhone simulator, installs FurSim and takes screenshots of a few states.
set -uo pipefail
APP="$1"          # path to FurSim.app
OUT="$2"          # output folder
UDID="$3"
BUNDLE=com.denis.fursim
mkdir -p "$OUT"

xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" "$APP"

shot() {  # name, seconds to wait, launch args...
  local name="$1"; local wait="$2"; shift 2
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" "$@"
  sleep "$wait"
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png"
  echo "saved $name"
}

# Warm-up launch (first launch compiles shaders and is slow).
xcrun simctl launch "$UDID" "$BUNDLE"; sleep 15
shot 01-ginger-rest         8
shot 02-ginger-hand-stroke  6.5 -demo YES -strength 0.7
shot 03-silver-comb         6.5 -demo YES -coat 1 -tool 1 -strength 0.8
shot 04-calico              8   -coat 4
shot 05-black-hand          6.5 -demo YES -coat 2 -strength 0.5
shot 06-white               8   -coat 3

xcrun simctl spawn "$UDID" log show --last 3m --predicate 'process == "FurSim"' --style compact > "$OUT/app-log.txt" 2>&1 || true
