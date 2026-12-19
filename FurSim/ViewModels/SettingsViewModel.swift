//
//  SettingsViewModel.swift
//  FurSim
//

import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel {
    @ObservationIgnored private let settingsModel: SettingsModel
    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let router: AppRouter
    @ObservationIgnored private let renderer: FurRenderer?

    var showManageSubscriptions = false
    var restoreMessage: String?

    // Replace with your real pages before release.
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacyURL = URL(string: "https://example.com/privacy")!
    static let supportEmail = "support@example.com"

    init(settings: SettingsModel, subscriptions: SubscriptionService, router: AppRouter, renderer: FurRenderer?) {
        self.settingsModel = settings
        self.subscriptions = subscriptions
        self.router = router
        self.renderer = renderer
    }

    var settings: AppSettings {
        get { settingsModel.settings }
        set { settingsModel.settings = newValue }
    }

    var isPremium: Bool { subscriptions.isPremium }

    var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    func selectQuality(_ quality: FurQuality) {
        if quality == .dense && !isPremium {
            router.presentPaywall(.settings)
            return
        }
        settings.quality = quality
    }

    func upgrade() { router.presentPaywall(.settings) }

    func manageSubscription() { showManageSubscriptions = true }

    func restore() async {
        await subscriptions.restore()
        restoreMessage = subscriptions.isPremium ? "Premium is active." : "No active subscription found for this Apple ID."
    }

    func combFurBack() {
        renderer?.resetFur()
    }

    func close() { router.dismiss() }
}
