import Foundation

/// Which build this is. `ci_scripts/ci_post_clone.sh` turns this on for TestFlight builds made from any branch
/// except `main`, so the App Store version never has it.
enum BuildFlavor {
    /// Testers can open Premium without a purchase while the subscriptions don't exist in App Store Connect yet.
    static let isInternalTest = false
}
