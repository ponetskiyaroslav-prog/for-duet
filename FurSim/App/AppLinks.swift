import Foundation

/// Everything to fill in before the App Store release lives here.
enum AppLinks {
    /// Apple's standard licence agreement. Replace it only if you write your own terms.
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    /// Your support address. While it is nil, Settings doesn't show "Contact support".
    static let supportEmail: String? = nil
}
