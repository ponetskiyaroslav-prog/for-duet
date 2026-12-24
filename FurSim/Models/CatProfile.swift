import Foundation

/// A cat the user pets.
struct CatProfile: Codable, Identifiable, Equatable {
    static let maxNameLength = 24

    var id: UUID
    var name: String
    var coat: CoatSource
    /// Total time spent petting this cat.
    var bondSeconds: Double
    var createdAt: Date
    var favoriteSpotFound: Bool

    init(id: UUID = UUID(), name: String, coat: CoatSource, bondSeconds: Double = 0,
         createdAt: Date = Date(), favoriteSpotFound: Bool = false) {
        self.id = id
        self.name = name
        self.coat = coat
        self.bondSeconds = bondSeconds
        self.createdAt = createdAt
        self.favoriteSpotFound = favoriteSpotFound
    }

    /// Fields added in later versions are optional in saved files, so an update never loses a cat.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        coat = try c.decode(CoatSource.self, forKey: .coat)
        bondSeconds = try c.decodeIfPresent(Double.self, forKey: .bondSeconds) ?? 0
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        favoriteSpotFound = try c.decodeIfPresent(Bool.self, forKey: .favoriteSpotFound) ?? false
    }

    static func starter() -> CatProfile { CatProfile(name: "Mochi", coat: .preset(.ginger)) }

    /// A name typed by the user, trimmed and shortened. Nil if nothing is left.
    static func cleanName(_ raw: String) -> String? {
        let name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
        return name.isEmpty ? nil : name
    }
}

// MARK: - Bond

extension CatProfile {
    static let maxBondLevel = 10

    /// 1...10. Quick at first, slower later: level n needs 2(n-1)² minutes of petting.
    var bondLevel: Int {
        min(Self.maxBondLevel, 1 + Int((max(bondSeconds, 0) / 120).squareRoot()))
    }

    /// 0...1 towards the next level.
    var bondProgress: Double {
        guard bondLevel < Self.maxBondLevel else { return 1 }
        let start = Self.seconds(forLevel: bondLevel)
        let end = Self.seconds(forLevel: bondLevel + 1)
        return min(max((bondSeconds - start) / (end - start), 0), 1)
    }

    var bondTitle: String { Self.title(forLevel: bondLevel) }

    static func seconds(forLevel level: Int) -> Double { Double((level - 1) * (level - 1)) * 120 }

    static func title(forLevel level: Int) -> String {
        let titles = ["Just met", "Curious", "Warming up", "At ease", "Trusting",
                      "Cuddly", "Close friends", "Inseparable", "Family", "Soulmates"]
        return titles[min(max(level, 1), titles.count) - 1]
    }

    /// Whole days since the cat arrived, counting the first one.
    func daysTogether(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: createdAt),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        return max(days, 0) + 1
    }
}

// MARK: - Favorite spot

extension CatProfile {
    /// Every cat has one place on its back it loves most. It comes from the cat's id, so it never moves.
    var favoriteSpot: SIMD2<Float> {
        let b = id.uuid
        return SIMD2(-2.4 + 4.8 * Float(b.0) / 255, -5.5 + 8.0 * Float(b.1) / 255)
    }

    static let favoriteSpotRadius: Float = 1.9
}
