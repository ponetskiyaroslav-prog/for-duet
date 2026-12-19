#!/bin/bash
# Records screen videos of the app in the simulator for TikTok / App Store previews.
# Simulator recordings have no sound, so each clip also saves the app's audio log
# (what the synth was asked to play, with wall-clock times) to re-render the sound offline.
set -uo pipefail
APP="$1"          # path to FurSim.app
OUT="$2"          # output folder
UDID="$3"
BUNDLE=com.denis.fursim
mkdir -p "$OUT"

now() { python3 -c 'import time; print("%.3f" % time.time())'; }

xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl install "$UDID" "$APP"

# Warm-up launch (first launch compiles shaders and is slow).
xcrun simctl launch "$UDID" "$BUNDLE" -skipOnboarding YES; sleep 15
DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)

clip() {  # name, seconds, launch args...
  local name="$1"; local secs="$2"; shift 2
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  rm -f "$DATA/Documents/audio-log.csv"
  sleep 1
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/$name.mp4" > "$OUT/$name.rec.log" 2>&1 &
  local rec=$!
  for _ in $(seq 1 200); do
    grep -q "Recording started" "$OUT/$name.rec.log" 2>/dev/null && break
    sleep 0.05
  done
  echo "record_start=$(now)" > "$OUT/$name.sync"
  xcrun simctl launch "$UDID" "$BUNDLE" -audioLog YES "$@"
  echo "launch=$(now)" >> "$OUT/$name.sync"
  sleep "$secs"
  kill -INT "$rec"; wait "$rec"
  echo "record_stop=$(now)" >> "$OUT/$name.sync"
  cp "$DATA/Documents/audio-log.csv" "$OUT/$name.audio.csv" 2>/dev/null || echo "no audio log for $name"
  echo "recorded $name ($(du -h "$OUT/$name.mp4" | cut -f1))"
}

COMMON=(-skipOnboarding YES -demo YES -showTouch YES -catName Mochi -bondMinutes 9)

clip grain-ginger 18 "${COMMON[@]}" -hideUI YES -coat ginger -demoPattern grain -demoDelay 1.5 -cameraZoom 1.9 -strength 0.6
clip play-calico  17 "${COMMON[@]}" -hideUI YES -premium YES -coat calico -demoPattern play -demoDelay 1.5 -cameraZoom 1.3 -strength 0.7
clip brush-silver 14 "${COMMON[@]}" -hideUI YES -premium YES -tool 1 -coat silver -demoPattern brush -demoDelay 1.5 -cameraZoom 1.15 -strength 0.8
clip scan         11 -skipOnboarding YES -sheet newCat -scanDemo YES
clip photo-coat   18 -skipOnboarding YES -demo YES -showTouch YES -premium YES -demoPhotoCoat YES -catName Luna -bondMinutes 3 -demoPattern grain -demoDelay 3 -cameraZoom 1.5 -strength 0.6
clip hand-ui      14 "${COMMON[@]}" -keepControls YES -coat ginger -demoDelay 1.5 -strength 0.6

xcrun simctl spawn "$UDID" log show --last 10m --predicate 'process == "FurSim" AND (messageType == error OR messageType == fault)' --style compact > "$OUT/app-errors.txt" 2>&1 || true
ls -la "$OUT"
