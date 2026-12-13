//
//  FurSettings.swift
//  FurSim
//

import SwiftUI

enum FurTool: Int, CaseIterable, Identifiable {
    case hand = 0
    case comb = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .hand: return "Рука"
        case .comb: return "Расчёска"
        }
    }

    /// Tool radius on the skin, cm.
    var radius: Float {
        switch self {
        case .hand: return 1.7
        case .comb: return 2.3
        }
    }
}

enum CoatKind: Int, CaseIterable, Identifiable {
    case ginger = 0, silver, black, white, calico

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .ginger: return "Рыжий полосатый"
        case .silver: return "Серебристый табби"
        case .black: return "Чёрный"
        case .white: return "Белый"
        case .calico: return "Трёхцветный"
        }
    }
}

enum FurQuality: Int, CaseIterable, Identifiable {
    case low = 0, medium, high

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .low: return "Быстро"
        case .medium: return "Баланс"
        case .high: return "Густо"
        }
    }

    var strandCount: Int {
        switch self {
        case .low: return 40_000
        case .medium: return 80_000
        case .high: return 140_000
        }
    }
}

/// UI state shared between SwiftUI and the Metal renderer (main thread only).
final class FurSettings: ObservableObject {
    @Published var tool: FurTool = .hand
    /// 0...1, how hard the palm presses / how deep the comb goes.
    @Published var strength: Double = 0.5
    /// Hair length multiplier.
    @Published var length: Double = 1.0
    @Published var coat: CoatKind = .ginger
    @Published var quality: FurQuality = .medium
    @Published var purrEnabled = true
    @Published var tiltGravity = true
    @Published var breathing = true

    /// Written by the renderer ~10 times a second, read by the UI.
    @Published var purrLevel: Double = 0

    /// Set by the UI, consumed by the renderer on the next frame.
    var resetRequested = false

    /// Lets launch arguments preset the state, e.g. `-coat 2 -tool 1 -strength 0.8` (used by CI screenshots).
    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "coat") != nil, let c = CoatKind(rawValue: defaults.integer(forKey: "coat")) {
            coat = c
        }
        if defaults.object(forKey: "tool") != nil, let t = FurTool(rawValue: defaults.integer(forKey: "tool")) {
            tool = t
        }
        if defaults.object(forKey: "strength") != nil {
            strength = min(max(defaults.double(forKey: "strength"), 0), 1)
        }
    }

    func reset() {
        resetRequested = true
    }
}
