# Fur & Purr: release checklist

What is already in the code, and what only you can do in App Store Connect / Xcode.

## Already in the app
- StoreKit 2 subscriptions: `com.denis.fursim.premium.monthly` ($4.99/mo) and `com.denis.fursim.premium.yearly` ($29.99/yr),
  one subscription group "Premium". Paywall with price, period, renewal terms, Restore, Terms and Privacy links,
  Manage subscription in Settings.
- Free trial is shown only when the App Store says the user is eligible (introductory offer).
- `Products.storekit` for testing purchases locally (Xcode: Product > Scheme > Edit Scheme > Run > Options > StoreKit Configuration).
- Privacy manifest (`PrivacyInfo.xcprivacy`): no tracking, no data collected, UserDefaults reason CA92.1.
- Photos are picked with the system photo picker: no photo library permission prompt, nothing leaves the device.
- `ITSAppUsesNonExemptEncryption = NO` (no export compliance questions).
- iPhone only, portrait, iOS 17+.

## Free vs Premium (change in code if you want a different split)
| Free | Premium |
|---|---|
| 1 cat, Ginger and Silver tabby coats | Up to 12 cats, all coats |
| Hand tool, purring, fur sounds | Brush tool |
| Light and Balanced density | Dense fur |
| Photo coat preview | Saving your cat's coat from a photo |

Paywall appears: after onboarding (can be closed), on the brush, on locked coats, on saving a photo coat, on a second cat.

## Your steps
1. **Apple Developer**: set your Team in Xcode (Signing & Capabilities). Change the bundle id `com.denis.fursim`
   if you want another one, and then also the product ids in `SubscriptionService.swift` and `Products.storekit`.
2. **App Store Connect > App**: create the app with the same bundle id. Name idea: "Fur & Purr" (check availability).
3. **Subscriptions**: create group "Premium" and two auto-renewable subscriptions with the ids above.
   Prices: $4.99 monthly, $29.99 yearly (or your choice). Introductory offer: free trial (3 days monthly,
   1 week yearly in the test config, your choice). Add the localized display name and description, and a review screenshot of the paywall.
4. **Paid Applications agreement, tax and banking** must be active, or products won't load.
5. **Links**: replace `privacyURL` and `supportEmail` in `SettingsViewModel.swift` with your real privacy policy page
   and support address. Terms link currently points to Apple's standard EULA, which is fine if you use it.
6. **App Privacy** questionnaire: "Data Not Collected" matches the current code (no analytics, no network).
7. **Screenshots**: the CI produces 6.3" screenshots (1206x2622). App Store also wants 6.9" (1320x2868);
   change the simulator in the workflow to an iPhone Pro Max to get them.
8. **TestFlight**: archive from Xcode (Product > Archive) and upload. Test a sandbox purchase on device.
9. **Review notes**: mention that the photo feature works fully on device and that Premium can be tested with a sandbox account.

## Launch arguments (debug builds, used by CI screenshots)
`-skipOnboarding YES`, `-premium YES`, `-demo YES` (virtual finger), `-tool 0|1`, `-strength 0.7`,
`-coat ginger|silver|black|white|calico`, `-catName Luna`, `-bondMinutes 10`, `-demoPhotoCoat YES`,
`-sheet paywall|cats|newCat|settings`, `-scanDemo YES`, `-demoPrices YES`.
