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

# Motion check: untouched fur for a few seconds, with and without breathing.
clip() {  # name, seconds, launch args...
  local name="$1"; local secs="$2"; shift 2
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" "$@"
  sleep 4
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/$name.mp4" > "$OUT/$name.rec.log" 2>&1 &
  local rec=$!
  sleep "$secs"
  kill -INT "$rec"; wait "$rec"
  ls -la "$OUT/$name.mp4" || true
}
clip idle-breathing   5 -skipOnboarding YES -hideUI YES -cameraZoom 1.9
clip idle-still       5 -skipOnboarding YES -hideUI YES -cameraZoom 1.9 -noBreathing YES

xcrun simctl spawn "$UDID" log show --last 5m --predicate 'process == "FurSim" AND (messageType == error OR messageType == fault)' --style compact > "$OUT/app-errors.txt" 2>&1 || true
