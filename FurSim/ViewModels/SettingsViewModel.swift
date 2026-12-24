import Foundation
import Observation
import StoreKit

@MainActor
@Observable
final class SettingsViewModel {
    var isManagingSubscription = false
    var message: String?

    @ObservationIgnored private let model: SettingsModel
    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let sound: SoundEngine
    @ObservationIgnored private let router: AppRouter

    init(settings: SettingsModel, subscriptions: SubscriptionService, sound: SoundEngine, router: AppRouter) {
        model = settings
        self.subscriptions = subscriptions
        self.sound = sound
        self.router = router
    }

    var settings: AppSettings {
        get { model.settings }
        set {
            let old = model.settings
            model.settings = newValue
            if old.playInSilentMode != newValue.playInSilentMode { sound.setPlayInSilentMode(newValue.playInSilentMode) }
        }
    }

    var isPremium: Bool { subscriptions.isPremium }

    /// The density that is really drawn: a lapsed subscription falls back to Balanced.
    var quality: FurQuality {
        get { settings.quality.isPremium && !isPremium ? .balanced : settings.quality }
        set {
            guard !newValue.isPremium || isPremium else {
                router.presentPaywall(.density) { [model] in model.settings.quality = newValue }
                return
            }
            settings.quality = newValue
        }
    }

    var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1.0") (\(info?["CFBundleVersion"] as? String ?? "1"))"
    }

    func upgrade() { router.presentPaywall(.settings) }

    func restore() async {
        do {
            try await subscriptions.restore()
            message = isPremium ? "Premium is on." : "There is no active subscription on this Apple Account."
        } catch StoreKitError.userCancelled {
        } catch {
            message = "The App Store didn't answer. Please try again in a moment."
        }
    }

    func close() { router.sheet = nil }
}
