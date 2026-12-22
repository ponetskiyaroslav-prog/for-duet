import CoreGraphics
import Foundation
import Observation

/// The user's cats and which one is on screen.
@MainActor
@Observable
final class CatLibrary {
    static let freeLimit = 1
    static let premiumLimit = 12

    private(set) var cats: [CatProfile]
    private(set) var selectedID: UUID

    /// A coat being tried on (in the editor or behind the paywall). Hides the selected cat's own coat.
    var tryOn: CoatPicture?

    @ObservationIgnored private let store: CatStore
    @ObservationIgnored private var images: [String: CGImage] = [:]
    @ObservationIgnored private var unsavedPetting = 0.0

    init(store: CatStore) {
        self.store = store
        let loaded = store.loadCats()
        cats = loaded
        selectedID = loaded.first { $0.id == store.selectedCatID }?.id ?? loaded[0].id
        applyLaunchOptions()
    }

    var selected: CatProfile { cats.first { $0.id == selectedID } ?? cats[0] }

    func cat(_ id: UUID) -> CatProfile? { cats.first { $0.id == id } }

    // MARK: Changes

    func select(_ id: UUID) {
        guard id != selectedID, cats.contains(where: { $0.id == id }) else { return }
        commitPetting()
        selectedID = id
        store.selectedCatID = id
    }

    func add(_ cat: CatProfile) {
        cats.append(cat)
        select(cat.id)
        store.save(cats)
    }

    func update(_ id: UUID, name: String, coat: CoatSource) {
        guard let i = cats.firstIndex(where: { $0.id == id }) else { return }
        let old = cats[i].coat
        cats[i].name = name
        cats[i].coat = coat
        if old != coat { forgetImage(of: old) }
        store.save(cats)
    }

    func rename(_ id: UUID, to name: String) {
        guard let cat = cat(id) else { return }
        update(id, name: name, coat: cat.coat)
    }

    /// The last cat can't be deleted: there is always someone to pet.
    func delete(_ id: UUID) {
        guard cats.count > 1, let i = cats.firstIndex(where: { $0.id == id }) else { return }
        forgetImage(of: cats[i].coat)
        if selectedID == id { select(cats[i == 0 ? 1 : 0].id) }
        cats.removeAll { $0.id == id }
        store.save(cats)
    }

    func markFavoriteSpotFound() {
        guard let i = cats.firstIndex(where: { $0.id == selectedID }) else { return }
        cats[i].favoriteSpotFound = true
        store.save(cats)
    }

    // MARK: Bond

    /// Called every frame while petting. The cats change (and the UI redraws) only once a second.
    func addPetting(seconds: Double) {
        unsavedPetting += seconds
        if unsavedPetting >= 1 { commitPetting() }
    }

    private func commitPetting() {
        guard unsavedPetting > 0, let i = cats.firstIndex(where: { $0.id == selectedID }) else { return }
        cats[i].bondSeconds += unsavedPetting
        unsavedPetting = 0
        store.saveSoon(cats)
    }

    /// Writes everything to disk now. Call when the app leaves the screen.
    func flush() {
        commitPetting()
        store.save(cats)
        store.waitUntilSaved()
    }

    // MARK: Photo coats

    func saveCoatImage(_ image: CGImage) -> CoatSource? {
        guard let name = store.saveCoatImage(image) else { return nil }
        images[name] = image
        return .photo(fileName: name)
    }

    func coatImage(named name: String) -> CGImage? {
        if let image = images[name] { return image }
        let image = store.loadCoatImage(named: name)
        images[name] = image
        return image
    }

    private func forgetImage(of coat: CoatSource) {
        guard case .photo(let name) = coat else { return }
        images[name] = nil
        store.deleteCoatImage(named: name)
    }

    // MARK: CI

    /// `-coat calico -catName Luna -bondMinutes 9 -demoCats YES`
    private func applyLaunchOptions() {
        guard let i = cats.firstIndex(where: { $0.id == selectedID }) else { return }
        if let preset = LaunchOptions.string("coat").flatMap(CoatPreset.init) { cats[i].coat = .preset(preset) }
        if let name = LaunchOptions.string("catName") { cats[i].name = name }
        if let minutes = LaunchOptions.number("bondMinutes") { cats[i].bondSeconds = minutes * 60 }
        if LaunchOptions.flag("demoCats") {
            cats = [cats[i],
                    CatProfile(name: "Olive", coat: .preset(.tortie), bondSeconds: 60 * 61, createdAt: Date() - 86_400 * 40, favoriteSpotFound: true),
                    CatProfile(name: "Bean", coat: .preset(.gray), bondSeconds: 60 * 20, createdAt: Date() - 86_400 * 12)]
        }
    }
}
