import Foundation
import Observation

@MainActor
@Observable
final class SettingsModel {
    @ObservationIgnored private let store: SettingsStore

    var settings: AppSettings {
        didSet { if settings != oldValue { store.save(settings) } }
    }

    var hasCompletedOnboarding: Bool {
        didSet { store.hasCompletedOnboarding = hasCompletedOnboarding }
    }

    init(store: SettingsStore) {
        self.store = store
        settings = store.load()
        hasCompletedOnboarding = LaunchOptions.flag("skipOnboarding") || store.hasCompletedOnboarding
    }
}
