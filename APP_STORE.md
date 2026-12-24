# Fur & Purr: release checklist

## Already in the app
- StoreKit 2 subscriptions `com.denis.fursim.premium.yearly` ($29.99) and `com.denis.fursim.premium.monthly` ($4.99) in one group.
  The paywall shows price, period, trial, renewal terms, Restore, Terms and Privacy. Settings has Manage subscription.
- A free trial is offered only when the App Store says the user can still get one.
- Privacy manifest: no tracking, no data collected. The app makes no network requests of its own.
- Photos come through the system picker, so there is no permission prompt. They are processed on the iPhone.
- Privacy screen inside the app. `ITSAppUsesNonExemptEncryption = NO`. iPhone only, portrait, iOS 17+.

## Free and Premium
| Free | Premium |
|---|---|
| 1 cat, Ginger and Silver tabby | Up to 12 cats, all 8 coats |
| Hand, purring, fur sounds, favorite spot, bond | Brush, Nap mode |
| Light and Balanced fur | Dense fur |
| Trying on any coat and your cat's fur from a photo | Keeping them |

To move a feature to the other side, change `isPremium` in `FurTool`, `FurQuality` or `Coat`, or `startNap` in `PettingViewModel`.

The paywall opens after onboarding, and when the user taps something Premium. After a purchase the app finishes
what they were doing: saves the cat, picks up the brush, starts the nap.

## Your steps
1. **Xcode**: choose your Team. If you change the bundle id `com.denis.fursim`, change the product ids in
   `SubscriptionService.swift` and `Config/Products.storekit` too.
2. **App Store Connect**: create the app with the same bundle id. Check that the name "Fur & Purr" is free.
3. **Subscriptions**: a group "Premium" with the two ids above, prices, and introductory offers (the test file has
   3 days for monthly and 1 week for yearly). Add names, descriptions and a review screenshot of the paywall.
4. **Paid Applications agreement, tax and banking** must be active, or the products don't load.
5. **Support address**: put it into `AppLinks.supportEmail`; until then Settings hides "Contact support".
6. **Privacy policy URL**: App Store Connect needs a public page. The text of the Privacy screen in the app is a good start.
7. **App Privacy**: "Data Not Collected" matches the code.
8. **Screenshots**: CI makes 6.3" ones. For 6.9", set `kind: "Pro Max"` in `pictures.yml`.
9. **TestFlight**: builds come from Xcode Cloud, see `XCODE_CLOUD.md`. Until the subscriptions exist, tester builds show
   "Unlock for testing" on the paywall; builds from the "App Store" workflow never do. Then make a sandbox purchase on a real iPhone.

## Launch arguments (debug builds only; a release build ignores them)
`-skipOnboarding YES`, `-onboardingStep 0|1|2`, `-premium YES`, `-demoPrices YES`, `-demoCats YES`,
`-screen paywall|brushPaywall|photoPaywall|cats|editor|photo|adjust|settings|nap|sleep`, `-photoPath /path`,
`-coat ginger|silver|brown|black|white|gray|calico|tortie`, `-catName Luna`, `-bondMinutes 9`, `-tool 0|1`, `-strength 0.7`,
`-demo YES`, `-demoPattern grain|play|brush`, `-showTouch YES`, `-hideUI YES`, `-keepControls YES`, `-cameraZoom 1.9`,
`-captureSeconds 12`, `-audioLog YES`, `-noBreathing YES`.
