#!/bin/bash
# Boots an iPhone simulator, installs the app and takes screenshots of the main screens.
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
xcrun simctl launch "$UDID" "$BUNDLE" -skipOnboarding YES; sleep 15

shot 01-onboarding        8
shot 02-petting-hand      6.5 -skipOnboarding YES -keepControls YES -demo YES -strength 0.6 -catName Mochi -bondMinutes 9
shot 03-brush-silver      6.5 -skipOnboarding YES -premium YES -demo YES -tool 1 -coat silver -strength 0.8 -catName Smokey
shot 04-photo-coat        12  -skipOnboarding YES -demoPhotoCoat YES -catName Luna -bondMinutes 3
shot 05-add-cat-scan      12  -skipOnboarding YES -sheet newCat -scanDemo YES
shot 06-paywall           6   -skipOnboarding YES -sheet paywall -demoPrices YES
shot 07-cats              6   -skipOnboarding YES -sheet cats -premium YES -catName Mochi -bondMinutes 14
shot 08-settings          6   -skipOnboarding YES -sheet settings

# Same macro "grain" clip twice: the simulator's screen recording (uneven frame times) and the app's
# own steady 60 fps capture (fixed 1/60 s step). Shows whether jumping comes from the recording.
DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)
CLIP_ARGS=(-skipOnboarding YES -demo YES -showTouch YES -catName Mochi -bondMinutes 9 -hideUI YES
           -coat ginger -demoPattern grain -demoDelay 1.5 -cameraZoom 1.9 -strength 0.6)
xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
rm -f "$DATA/Documents/capture.mp4" "$DATA/Documents/capture.done"
sleep 1
xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/compare-simrecord.mp4" > "$OUT/compare.rec.log" 2>&1 &
REC=$!
sleep 1
xcrun simctl launch "$UDID" "$BUNDLE" "${CLIP_ARGS[@]}" -captureVideo YES -captureSeconds 12
sleep 20
kill -INT "$REC"; wait "$REC"
# The app's capture runs slower than real time in the simulator (it copies every frame), but its
# timeline is fixed at 60 fps, so the video plays at the right speed.
for _ in $(seq 1 180); do [ -f "$DATA/Documents/capture.done" ] && break; sleep 1; done
cp "$DATA/Documents/capture.mp4" "$OUT/compare-appcapture.mp4" 2>/dev/null || echo "no app capture"
ls -la "$OUT"/compare-*.mp4 || true

xcrun simctl spawn "$UDID" log show --last 5m --predicate 'process == "FurSim" AND (messageType == error OR messageType == fault)' --style compact > "$OUT/app-errors.txt" 2>&1 || true
