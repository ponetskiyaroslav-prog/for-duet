//
//  CatProfile.swift
//  FurSim
//

import Foundation

/// A cat the user pets. Persisted as JSON by `CatStore`.
struct CatProfile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var coat: CoatSource
    /// Total time spent petting this cat.
    var bondSeconds: Double = 0
    var createdAt = Date()

    static let starter = CatProfile(name: "Mochi", coat: .preset(.ginger))

    /// Bond level 1...10, grows quickly at first and slower later (sqrt of minutes).
    var bondLevel: Int {
        let minutes = bondSeconds / 60
        return min(10, 1 + Int((minutes / 2).squareRoot()))
    }

    /// Progress (0...1) towards the next bond level.
    var bondProgress: Double {
        guard bondLevel < 10 else { return 1 }
        let minutes = bondSeconds / 60
        let current = pow(Double(bondLevel - 1), 2) * 2
        let next = pow(Double(bondLevel), 2) * 2
        return min(max((minutes - current) / (next - current), 0), 1)
    }
}
