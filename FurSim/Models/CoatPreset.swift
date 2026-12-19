//
//  CoatPreset.swift
//  FurSim
//

import SwiftUI

/// Built-in coats drawn procedurally by the shader. `shaderIndex` must match `coatColor` in FurShaders.metal.
enum CoatPreset: String, CaseIterable, Identifiable, Codable {
    case ginger, silver, black, white, calico

    var id: String { rawValue }

    var shaderIndex: Int {
        switch self {
        case .ginger: return 0
        case .silver: return 1
        case .black: return 2
        case .white: return 3
        case .calico: return 4
        }
    }

    var title: String {
        switch self {
        case .ginger: return "Ginger tabby"
        case .silver: return "Silver tabby"
        case .black: return "Black"
        case .white: return "White"
        case .calico: return "Calico"
        }
    }

    /// Two colours for swatches in the UI.
    var swatch: [Color] {
        switch self {
        case .ginger: return [Color(red: 0.93, green: 0.60, blue: 0.27), Color(red: 0.60, green: 0.27, blue: 0.08)]
        case .silver: return [Color(red: 0.80, green: 0.79, blue: 0.77), Color(red: 0.15, green: 0.14, blue: 0.14)]
        case .black: return [Color(red: 0.12, green: 0.11, blue: 0.12), Color(red: 0.04, green: 0.04, blue: 0.04)]
        case .white: return [Color(red: 0.97, green: 0.95, blue: 0.92), Color(red: 0.86, green: 0.80, blue: 0.72)]
        case .calico: return [Color(red: 0.95, green: 0.93, blue: 0.89), Color(red: 0.90, green: 0.52, blue: 0.20), Color(red: 0.07, green: 0.06, blue: 0.06)]
        }
    }

    /// Free users get these; the rest need Premium.
    var isFree: Bool { self == .ginger || self == .silver }
}

/// Where a cat's coat comes from.
enum CoatSource: Codable, Equatable {
    case preset(CoatPreset)
    /// A coat texture generated from the user's photo, stored as a PNG with this file name.
    case photo(fileName: String)

    /// Shader index of the photo texture coat (FUR_COAT_PHOTO).
    static let photoShaderIndex = Int(FUR_COAT_PHOTO)

    var shaderIndex: Int {
        switch self {
        case .preset(let p): return p.shaderIndex
        case .photo: return Self.photoShaderIndex
        }
    }

    var needsPremium: Bool {
        switch self {
        case .preset(let p): return !p.isFree
        case .photo: return true
        }
    }
}
