import CoreGraphics
import Foundation

/// Built-in coats, painted by `paintCoat` in FurShaders.metal.
enum CoatPreset: String, CaseIterable, Identifiable, Codable {
    case ginger, silver, brown, black, white, gray, calico, tortie

    var id: String { rawValue }

    /// Must match the branches of `paintCoat`.
    var paintIndex: UInt32 { UInt32(Self.allCases.firstIndex(of: self)!) }

    var title: String {
        switch self {
        case .ginger: return "Ginger tabby"
        case .silver: return "Silver tabby"
        case .brown: return "Brown tabby"
        case .black: return "Black"
        case .white: return "White"
        case .gray: return "Blue gray"
        case .calico: return "Calico"
        case .tortie: return "Tortoiseshell"
        }
    }

    var isPremium: Bool { !(self == .ginger || self == .silver) }
}

/// Where a cat's coat comes from.
enum CoatSource: Codable, Equatable {
    case preset(CoatPreset)
    /// Made from the user's photo; a PNG with this name in `CatStore`.
    case photo(fileName: String)

    var isPremium: Bool {
        switch self {
        case .preset(let preset): return preset.isPremium
        case .photo: return true
        }
    }
}

/// What the renderer needs to dress the cat.
enum CoatPicture: Equatable {
    case preset(CoatPreset)
    case image(CGImage)

    static func == (a: CoatPicture, b: CoatPicture) -> Bool {
        switch (a, b) {
        case (.preset(let x), .preset(let y)): return x == y
        case (.image(let x), .image(let y)): return x === y
        default: return false
        }
    }
}
