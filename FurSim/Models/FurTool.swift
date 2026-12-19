//
//  FurTool.swift
//  FurSim
//

import Foundation

enum FurTool: Int, CaseIterable, Identifiable, Codable {
    case hand = 0
    case brush = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .hand: return "Hand"
        case .brush: return "Brush"
        }
    }

    var systemImage: String {
        switch self {
        case .hand: return "hand.raised.fill"
        case .brush: return "paintbrush.pointed.fill"
        }
    }

    /// Tool radius on the skin, cm.
    var radius: Float {
        switch self {
        case .hand: return 1.7
        case .brush: return 2.3
        }
    }

    var isPremium: Bool { self == .brush }
}
