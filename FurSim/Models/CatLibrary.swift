//
//  CatLibrary.swift
//  FurSim
//
//  The user's cats and which one is on screen. Source of truth shared by view models.
//

import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class CatLibrary {
    @ObservationIgnored private let store: CatStore
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var coatImageCache: [String: CGImage] = [:]

    private(set) var cats: [CatProfile]
    private(set) var selectedID: UUID

    /// A coat being previewed (while creating a cat). Overrides the selected cat's coat on screen.
    var previewCoat: (source: CoatSource, image: CGImage?)?

    static let freeCatLimit = 1
    static let premiumCatLimit = 12

    init(store: CatStore) {
        self.store = store
        let loaded = store.loadCats()
        cats = loaded
        selectedID = store.selectedCatID.flatMap { id in loaded.first { $0.id == id }?.id } ?? loaded[0].id
    }

    var selected: CatProfile {
        cats.first { $0.id == selectedID } ?? cats[0]
    }

    func select(_ id: UUID) {
        guard cats.contains(where: { $0.id == id }) else { return }
        selectedID = id
        store.selectedCatID = id
    }

    func add(_ cat: CatProfile) {
        cats.append(cat)
        select(cat.id)
        store.saveCats(cats)
    }

    func rename(_ id: UUID, to name: String) {
        guard let i = cats.firstIndex(where: { $0.id == id }) else { return }
        cats[i].name = name
        store.saveCats(cats)
    }

    func delete(_ id: UUID) {
        guard cats.count > 1, let i = cats.firstIndex(where: { $0.id == id }) else { return }
        if case .photo(let file) = cats[i].coat {
            store.deleteCoatImage(named: file)
            coatImageCache[file] = nil
        }
        cats.remove(at: i)
        if selectedID == id { select(cats[0].id) }
        store.saveCats(cats)
    }

    /// Adds petting time to the selected cat. Saves at most every 5 seconds.
    func addBond(seconds: Double) {
        guard let i = cats.firstIndex(where: { $0.id == selectedID }) else { return }
        cats[i].bondSeconds += seconds
        if Date().timeIntervalSince(lastSave) > 5 {
            lastSave = Date()
            store.saveCats(cats)
        }
    }

    func flush() {
        store.saveCats(cats)
    }

    func saveCoatImage(_ image: CGImage) -> String? {
        guard let name = store.saveCoatImage(image) else { return nil }
        coatImageCache[name] = image
        return name
    }

    func coatImage(for source: CoatSource) -> CGImage? {
        guard case .photo(let file) = source else { return nil }
        if let cached = coatImageCache[file] { return cached }
        let image = store.loadCoatImage(named: file)
        coatImageCache[file] = image
        return image
    }

    /// `-coat calico` / `-catName Luna` launch arguments (CI screenshots).
    func applyLaunchArguments() {
        let defaults = UserDefaults.standard
        guard let i = cats.firstIndex(where: { $0.id == selectedID }) else { return }
        if let raw = defaults.string(forKey: "coat"), let preset = CoatPreset(rawValue: raw) {
            cats[i].coat = .preset(preset)
        }
        if let name = defaults.string(forKey: "catName") {
            cats[i].name = name
        }
        if defaults.object(forKey: "bondMinutes") != nil {
            cats[i].bondSeconds = defaults.double(forKey: "bondMinutes") * 60
        }
    }
}
