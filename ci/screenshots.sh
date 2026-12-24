#!/bin/bash
# Screenshots of every screen. Usage: screenshots.sh FurSim.app out-folder simulator-id [small]
set -uo pipefail
APP="$1"; OUT="$2"; UDID="$3"; SET="${4:-full}"
BUNDLE=com.denis.fursim
mkdir -p "$OUT"
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl install "$UDID" "$APP"

shot() {  # name, seconds, launch arguments...
  local name="$1" wait="$2"; shift 2
  xcrun simctl terminate "$UDID" $BUNDLE >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" $BUNDLE "$@" >/dev/null
  sleep "$wait"
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png" >/dev/null 2>&1 && echo "saved $name"
}

# Photos of real cats, only for checking "your cat's fur from a photo". They aren't part of the app.
CATS="$(mktemp -d)"
curl -sfL -o "$CATS/chelsea.png" https://raw.githubusercontent.com/scikit-image/scikit-image/main/skimage/data/chelsea.png
curl -sfL -A "for-duet-ci/1.0" -o "$CATS/lying.jpg" "https://commons.wikimedia.org/wiki/Special:FilePath/Felis_silvestris_catus_lying_on_rice_straw.jpg?width=1600"
curl -sfL -A "for-duet-ci/1.0" -o "$CATS/tabby.jpg" "https://commons.wikimedia.org/wiki/Special:FilePath/Cat_August_2010-4.jpg?width=1600"
file "$CATS"/*
cat > "$OUT/CREDITS.txt" <<'C'
Cat photos used to test the photo coat (not part of the app):
chelsea.png: Stefan van der Walt, scikit-image test data, CC0
lying.jpg: "Felis silvestris catus lying on rice straw" by Basile Morin, Wikimedia Commons, CC BY-SA 4.0
tabby.jpg: "Cat August 2010-4" by Alvesgaspar, Wikimedia Commons, CC BY-SA 3.0
C

shot warm-up 14 -skipOnboarding YES
HOME_ARGS=(-skipOnboarding YES -catName Mochi -bondMinutes 9)
if [ "$SET" = small ]; then
  shot small-1-onboarding 7
  shot small-2-petting 6 "${HOME_ARGS[@]}" -keepControls YES -demo YES
  shot small-3-editor 6 "${HOME_ARGS[@]}" -screen editor
  shot small-4-paywall 7 "${HOME_ARGS[@]}" -screen paywall -demoPrices YES
  shot small-5-paywall-large-text 7 "${HOME_ARGS[@]}" -screen paywall -demoPrices YES -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
  shot small-6-petting-large-text 6 "${HOME_ARGS[@]}" -keepControls YES -UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL
else
  shot 01-onboarding-pet 6.5
  shot 02-onboarding-name 5 -onboardingStep 1
  shot 03-onboarding-photo 5 -onboardingStep 2
  shot 04-petting-hand 6.2 "${HOME_ARGS[@]}" -demo YES -keepControls YES -strength 0.6
  shot 05-brush 6.2 "${HOME_ARGS[@]}" -premium YES -demo YES -keepControls YES -tool 1 -coat silver -strength 0.8 -catName Smokey
  shot 06-editor 6 "${HOME_ARGS[@]}" -screen editor
  shot 07-photo-tabby 22 "${HOME_ARGS[@]}" -screen photo -photoPath "$CATS/tabby.jpg"
  shot 08-photo-adjust 24 "${HOME_ARGS[@]}" -screen adjust -photoPath "$CATS/tabby.jpg"
  shot 09-photo-lying 22 "${HOME_ARGS[@]}" -screen photo -photoPath "$CATS/lying.jpg"
  shot 10-photo-lying-adjust 24 "${HOME_ARGS[@]}" -screen adjust -photoPath "$CATS/lying.jpg"
  shot 11-photo-face 22 "${HOME_ARGS[@]}" -screen photo -photoPath "$CATS/chelsea.png"
  shot 12-paywall 7 "${HOME_ARGS[@]}" -screen paywall -demoPrices YES
  shot 13-paywall-brush 7 "${HOME_ARGS[@]}" -screen brushPaywall -demoPrices YES
  shot 14-cats 6 "${HOME_ARGS[@]}" -premium YES -demoCats YES -screen cats
  shot 15-settings 6 "${HOME_ARGS[@]}" -screen settings
  shot 16-nap 6 "${HOME_ARGS[@]}" -premium YES -screen nap
  shot 17-nap-sleeping 8 "${HOME_ARGS[@]}" -premium YES -screen sleep
  for coat in brown black white gray calico tortie; do
    shot "20-coat-$coat" 5.5 "${HOME_ARGS[@]}" -premium YES -demo YES -keepControls YES -coat $coat
  done
fi
rm -f "$OUT/warm-up.png"
xcrun simctl spawn "$UDID" log show --last 15m --predicate 'process == "FurSim" AND (messageType == error OR messageType == fault)' --style compact 2>/dev/null | tail -200 > "$OUT/app-errors-$SET.txt" || true
