import Foundation
import Observation

/// Why the paywall was opened: sets its headline and what the cat behind it shows.
enum PaywallReason: String {
    case welcome, brush, nap, photoCoat, premiumCoat, moreCats, density, settings

    var headline: String {
        switch self {
        case .photoCoat: return "Keep your cat's real fur"
        case .brush: return "Brush your cat, slowly"
        case .nap: return "Fall asleep to purring"
        case .premiumCoat: return "Unlock every coat"
        case .moreCats: return "Room for every cat"
        case .density: return "The thickest, softest fur"
        case .welcome, .settings: return "A cat on your lap, anytime"
        }
    }
}

enum AppSheet: String, Identifiable {
    case cats, settings
    var id: String { rawValue }
}

/// What the cat editor works on.
enum EditorTarget: Equatable {
    case newCat
    case existing(UUID)
}

/// What is on screen on top of the fur. The fur itself is always there.
@MainActor
@Observable
final class AppRouter {
    var sheet: AppSheet?
    private(set) var paywall: PaywallReason?
    private(set) var editor: EditorTarget?
    var isNapping = false

    @ObservationIgnored private var afterUnlock: (() -> Void)?

    /// Opens the paywall over whatever is on screen. `then` runs only if the user subscribes,
    /// so they get what they tapped on without looking for it again.
    func presentPaywall(_ reason: PaywallReason, then: (() -> Void)? = nil) {
        sheet = nil
        afterUnlock = then
        paywall = reason
    }

    func closePaywall(unlocked: Bool) {
        let action = afterUnlock
        afterUnlock = nil
        paywall = nil
        if unlocked { action?() }
    }

    func openEditor(_ target: EditorTarget) {
        sheet = nil
        editor = target
    }

    func closeEditor() { editor = nil }
}
