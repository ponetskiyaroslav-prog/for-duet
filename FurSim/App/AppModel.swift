import Foundation
import UIKit

/// Creates every service once and hands them to the view models.
@MainActor
final class AppModel {
    let router = AppRouter()
    let settings: SettingsModel
    let subscriptions: SubscriptionService
    let library: CatLibrary
    let gallery: CoatGallery
    let sound = SoundEngine()
    let renderer: FurRenderer?
    let petting: PettingViewModel

    init() {
        let store = CatStore()
        settings = SettingsModel(store: SettingsStore())
        subscriptions = SubscriptionService()
        library = CatLibrary(store: store)
        renderer = FurRenderer()
        gallery = CoatGallery(library: library, painter: renderer?.painter)
        petting = PettingViewModel(renderer: renderer, sound: sound, library: library, gallery: gallery,
                                   settings: settings, subscriptions: subscriptions, router: router)
    }

    // MARK: Life cycle

    func didBecomeActive() {
        sound.start(playInSilentMode: settings.settings.playInSilentMode)
        renderer?.setRunning(true)
        Task { await subscriptions.refresh() }
    }

    func willResignActive() {
        renderer?.setRunning(false)
        sound.stop()
        library.flush()
    }

    // MARK: View models

    func makeOnboarding() -> OnboardingViewModel {
        OnboardingViewModel(settings: settings, library: library, petting: petting, router: router)
    }

    func makeCats() -> CatsViewModel {
        CatsViewModel(library: library, gallery: gallery, subscriptions: subscriptions, router: router)
    }

    func makeEditor(_ target: EditorTarget) -> CatEditorViewModel {
        CatEditorViewModel(target: target, library: library, gallery: gallery, subscriptions: subscriptions, router: router)
    }

    func makePaywall(_ reason: PaywallReason) -> PaywallViewModel {
        PaywallViewModel(reason: reason, subscriptions: subscriptions, router: router)
    }

    func makeSettings() -> SettingsViewModel {
        SettingsViewModel(settings: settings, subscriptions: subscriptions, sound: sound, router: router)
    }

    func makeNap() -> NapViewModel {
        NapViewModel(library: library, settings: settings, sound: sound, renderer: renderer, router: router)
    }
}
