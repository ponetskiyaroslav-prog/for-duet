import Foundation

/// Which build this is. `ci_scripts/ci_post_clone.sh` turns this on in the Xcode Cloud workflow for testers,
/// so the App Store version never has it. Keep it false in the repository.
enum BuildFlavor {
    /// Testers can open Premium without a purchase while the subscriptions don't exist in App Store Connect yet.
    static let isInternalTest = false
}
