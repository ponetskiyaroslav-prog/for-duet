//
//  SettingsStore.swift
//  FurSim
//

import Foundation

final class SettingsStore {
    private let defaults: UserDefaults
    private let settingsKey = "appSettings.v1"
    private let onboardingKey = "hasCompletedOnboarding"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AppSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    func save(_ settings: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: settingsKey)
        }
    }

    var hasCompletedOnboarding: Bool {
        get {
            // `-skipOnboarding YES` launch argument (CI screenshots).
            defaults.bool(forKey: "skipOnboarding") || defaults.bool(forKey: onboardingKey)
        }
        set { defaults.set(newValue, forKey: onboardingKey) }
    }
}
