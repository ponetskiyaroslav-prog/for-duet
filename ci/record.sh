#!/bin/bash
# Videos of the fur, drawn by the app itself at an even 60 fps. Usage: record.sh FurSim.app out-folder simulator-id
set -uo pipefail
APP="$1"; OUT="$2"; UDID="$3"
BUNDLE=com.denis.fursim
mkdir -p "$OUT"
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" $BUNDLE -skipOnboarding YES; sleep 12
DOCS="$(xcrun simctl get_app_container "$UDID" $BUNDLE data)/Documents"

capture() {  # name, seconds, launch arguments...
  local name="$1" secs="$2"; shift 2
  xcrun simctl terminate "$UDID" $BUNDLE >/dev/null 2>&1 || true
  rm -f "$DOCS"/capture.* "$DOCS"/audio-log.csv
  xcrun simctl launch "$UDID" $BUNDLE -skipOnboarding YES -hideUI YES -demo YES -showTouch YES \
    -audioLog YES -captureSeconds "$secs" "$@" >/dev/null
  for _ in $(seq 1 240); do [ -f "$DOCS/capture.done" ] && break; sleep 1; done
  cp "$DOCS/capture.mp4" "$OUT/$name.mp4" && cp "$DOCS/audio-log.csv" "$OUT/$name.audio.csv" && echo "recorded $name"
}

capture grain-ginger 12 -coat ginger -demoPattern grain -cameraZoom 1.9 -strength 0.6
capture whole-back 10 -coat ginger -strength 0.6
capture play-calico 13 -premium YES -coat calico -demoPattern play -cameraZoom 1.3 -strength 0.7
capture brush-silver 9 -premium YES -tool 1 -coat silver -demoPattern brush -cameraZoom 1.15 -strength 0.8
