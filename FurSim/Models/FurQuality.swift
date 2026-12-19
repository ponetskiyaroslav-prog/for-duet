//
//  FurQuality.swift
//  FurSim
//

import Foundation

enum FurQuality: Int, CaseIterable, Identifiable, Codable {
    case light = 0, balanced, dense

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .light: return "Light"
        case .balanced: return "Balanced"
        case .dense: return "Dense"
        }
    }

    var strandCount: Int {
        switch self {
        case .light: return 40_000
        case .balanced: return 80_000
        case .dense: return 140_000
        }
    }

    static let medium: FurQuality = .balanced
}
