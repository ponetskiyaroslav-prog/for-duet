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

# The app records its own frames at a steady 60 fps (-captureVideo): the simulator's screen recording
# drops frames in bursts and makes the fur look jumpy. The audio log is in video time (0 = first frame).
capture() {  # name, seconds, launch args...
  local name="$1"; local secs="$2"; shift 2
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  rm -f "$DATA/Documents/audio-log.csv" "$DATA/Documents/capture.mp4" "$DATA/Documents/capture.done"
  sleep 1
  xcrun simctl launch "$UDID" "$BUNDLE" -audioLog YES -captureVideo YES -captureSeconds "$secs" "$@"
  for _ in $(seq 1 300); do [ -f "$DATA/Documents/capture.done" ] && break; sleep 1; done
  sleep 1
  cp "$DATA/Documents/capture.mp4" "$OUT/$name.mp4" 2>/dev/null || echo "no capture for $name"
  cp "$DATA/Documents/audio-log.csv" "$OUT/$name.audio.csv" 2>/dev/null || echo "no audio log for $name"
  echo "record_start=0" > "$OUT/$name.sync"
  echo "captured $name ($(du -h "$OUT/$name.mp4" 2>/dev/null | cut -f1))"
}

COMMON=(-skipOnboarding YES -demo YES -showTouch YES -catName Mochi -bondMinutes 9 -hideUI YES -demoDelay 1.5)

capture grain-ginger 17 "${COMMON[@]}" -coat ginger -demoPattern grain -cameraZoom 1.9 -strength 0.6
capture play-calico  15 "${COMMON[@]}" -premium YES -coat calico -demoPattern play -cameraZoom 1.3 -strength 0.7
capture brush-silver 13 "${COMMON[@]}" -premium YES -tool 1 -coat silver -demoPattern brush -cameraZoom 1.15 -strength 0.8

xcrun simctl spawn "$UDID" log show --last 10m --predicate 'process == "FurSim" AND (messageType == error OR messageType == fault)' --style compact > "$OUT/app-errors.txt" 2>&1 || true
ls -la "$OUT"
