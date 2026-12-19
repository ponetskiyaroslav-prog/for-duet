//
//  AppModel.swift
//  FurSim
//
//  Composition root: creates the services once and the shared observable models
//  that view models talk to.
//

import Foundation
import Observation

/// Why the paywall was opened. Used for the headline and analytics later.
enum PaywallReason: String, Identifiable {
    case onboarding, brush, photoCoat, premiumCoat, secondCat, settings
    var id: String { rawValue }

    var headline: String {
        switch self {
        case .photoCoat: return "Keep your cat's real fur"
        case .brush: return "The brush is a Premium tool"
        case .premiumCoat: return "Unlock every coat"
        case .secondCat: return "Pet all your cats"
        case .onboarding, .settings: return "Fur & Purr Premium"
        }
    }
}

/// Which sheet is on screen. One at a time keeps navigation simple.
enum AppSheet: Identifiable, Equatable {
    case cats
    case newCat
    case settings
    case paywall(PaywallReason)

    var id: String {
        switch self {
        case .cats: return "cats"
        case .newCat: return "newCat"
        case .settings: return "settings"
        case .paywall(let r): return "paywall-\(r.rawValue)"
        }
    }
}

@MainActor
@Observable
final class AppRouter {
    var sheet: AppSheet?

    func show(_ sheet: AppSheet) { self.sheet = sheet }
    func dismiss() { sheet = nil }
    func presentPaywall(_ reason: PaywallReason) { sheet = .paywall(reason) }
}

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
        hasCompletedOnboarding = store.hasCompletedOnboarding
    }
}

@MainActor
final class AppModel {
    let subscriptions: SubscriptionService
    let library: CatLibrary
    let settings: SettingsModel
    let router: AppRouter
    let sound: SoundscapeEngine
    let renderer: FurRenderer?
    /// Created once: it owns the renderer's frame callback, so there must be exactly one.
    private(set) var petting: PettingViewModel!
    private(set) var onboarding: OnboardingViewModel?

    init() {
        subscriptions = SubscriptionService()
        library = CatLibrary(store: CatStore())
        settings = SettingsModel(store: SettingsStore())
        router = AppRouter()
        sound = SoundscapeEngine()
        renderer = FurRenderer()
        library.applyLaunchArguments()
        petting = PettingViewModel(renderer: renderer, sound: sound, library: library, settings: settings,
                                   subscriptions: subscriptions, router: router)
        if !settings.hasCompletedOnboarding {
            onboarding = OnboardingViewModel(settings: settings, library: library, router: router)
        }
    }

    // View model factories

    func makeCatsViewModel() -> CatsViewModel {
        CatsViewModel(library: library, subscriptions: subscriptions, router: router)
    }

    func makeNewCatViewModel() -> NewCatViewModel {
        NewCatViewModel(library: library, subscriptions: subscriptions, router: router)
    }

    func makePaywallViewModel(reason: PaywallReason) -> PaywallViewModel {
        PaywallViewModel(reason: reason, subscriptions: subscriptions, router: router)
    }

    func makeSettingsViewModel() -> SettingsViewModel {
        SettingsViewModel(settings: settings, subscriptions: subscriptions, router: router, renderer: renderer)
    }
}
