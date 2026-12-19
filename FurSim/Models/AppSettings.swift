//
//  AppSettings.swift
//  FurSim
//

import Foundation

/// User preferences, persisted by `SettingsStore`.
struct AppSettings: Codable, Equatable {
    var purrVolume: Double = 0.8
    var strokeSounds = true
    var haptics = true
    var quality: FurQuality = .balanced
    var furLength: Double = 1.0
    var tiltGravity = true
    var breathing = true
    var hideControlsWhilePetting = true
}
