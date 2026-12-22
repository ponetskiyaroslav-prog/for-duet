import CoreGraphics
import Foundation
import Observation

/// Name and coat of a cat, new or existing. Every choice is tried on at once on the fur above.
@MainActor
@Observable
final class CatEditorViewModel {
    enum Choice: Equatable {
        case preset(CoatPreset)
        case photo
    }

    enum PhotoState: Equatable {
        case none, working, ready
        case failed(String)
    }

    var name = ""
    private(set) var choice: Choice
    private(set) var photoState = PhotoState.none
    private(set) var scan: PhotoScan?
    /// The part of the photo the coat is made from.
    private(set) var area: FurArea?
    private(set) var photoCoat: CGImage?
    var isAdjustingPhoto = false

    let isNew: Bool

    @ObservationIgnored private let target: EditorTarget
    @ObservationIgnored private let original: CoatSource?
    @ObservationIgnored private let library: CatLibrary
    @ObservationIgnored private let gallery: CoatGallery
    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let router: AppRouter
    @ObservationIgnored private var work: Task<Void, Never>?

    init(target: EditorTarget, library: CatLibrary, gallery: CoatGallery, subscriptions: SubscriptionService, router: AppRouter) {
        self.target = target
        self.library = library
        self.gallery = gallery
        self.subscriptions = subscriptions
        self.router = router

        var cat: CatProfile?
        if case .existing(let id) = target { cat = library.cat(id) }
        isNew = cat == nil
        original = cat?.coat
        name = cat?.name ?? ""
        switch cat?.coat {
        case .preset(let preset): choice = .preset(preset)
        case .photo(let file):
            choice = .photo
            photoCoat = library.coatImage(named: file)
            photoState = .ready
        case nil:
            choice = .preset(.silver)
            library.tryOn = .preset(.silver)
        }
    }

    // MARK: For the view

    var title: String { isNew ? "New cat" : "Edit \(library.selected.name)" }
    var isPremium: Bool { subscriptions.isPremium }

    var needsUnlock: Bool {
        guard !isPremium else { return false }
        switch choice {
        case .photo: return true
        case .preset(let preset): return preset.isPremium
        }
    }

    var canSave: Bool {
        CatProfile.cleanName(name) != nil && (choice != .photo || photoState == .ready)
    }

    var saveTitle: String {
        if CatProfile.cleanName(name) == nil { return "Name your cat to save" }
        return needsUnlock ? "Unlock and save" : "Save"
    }

    /// Something to know about the last photo.
    var photoNote: String? {
        guard photoState == .ready, let scan else { return nil }
        return scan.foundCat ? nil : "I couldn't find a cat here. Tap Adjust and move the frame onto its fur."
    }

    func swatch(of preset: CoatPreset) -> CGImage? { gallery.swatch(of: .preset(preset)) }

    // MARK: Intents

    func choose(_ preset: CoatPreset) {
        choice = .preset(preset)
        library.tryOn = .preset(preset)
    }

    func choosePhotoCoat() {
        guard let photoCoat else { return }
        choice = .photo
        library.tryOn = .image(photoCoat)
    }

    /// `load` reads the picked photo; it may have to come from iCloud first.
    func usePhoto(_ load: @escaping () async throws -> Data?) {
        work?.cancel()               // a newer photo replaces one that is still being read
        choice = .photo
        photoState = .working
        work = Task {
            do {
                guard let data = try await load() else { throw PhotoCoatError.unreadable }
                let scan = try await PhotoCoatMaker.scan(data)
                let coat = try await PhotoCoatMaker.makeCoat(from: scan, area: scan.suggestedArea)
                guard !Task.isCancelled else { return }
                self.scan = scan
                area = scan.suggestedArea
                show(coat)
            } catch {
                guard !Task.isCancelled else { return }
                fail(error)
            }
        }
    }

    /// The user moved the frame on the photo.
    func adjust(to newArea: FurArea) {
        guard let scan else { return }
        work?.cancel()
        let previous = area
        area = newArea
        work = Task {
            do {
                let coat = try await PhotoCoatMaker.makeCoat(from: scan, area: newArea)
                guard !Task.isCancelled else { return }
                show(coat)
            } catch {
                guard !Task.isCancelled else { return }
                area = previous         // no fur there: keep the last good place
            }
        }
    }

    func save() {
        guard canSave, let cleanName = CatProfile.cleanName(name) else { return }
        guard !needsUnlock else {
            // The draft stays open under the paywall and is saved as soon as Premium is on.
            router.presentPaywall(choice == .photo ? .photoCoat : .premiumCoat) { [weak self] in self?.save() }
            return
        }
        guard let coat = finalCoat() else {
            photoState = .failed("The coat couldn't be saved. Is there free space on this iPhone?")
            return
        }
        switch target {
        case .newCat: library.add(CatProfile(name: cleanName, coat: coat))
        case .existing(let id): library.update(id, name: cleanName, coat: coat)
        }
        close()
    }

    func cancel() {
        work?.cancel()
        close()
    }

    // MARK: Private

    private func show(_ coat: CGImage) {
        photoCoat = coat
        photoState = .ready
        choice = .photo
        library.tryOn = .image(coat)
    }

    private func fail(_ error: Error) {
        let known = (error as? PhotoCoatError)?.errorDescription
        photoState = .failed(known ?? "This photo couldn't be loaded. If it is in iCloud, check your connection.")
    }

    private func finalCoat() -> CoatSource? {
        switch choice {
        case .preset(let preset):
            return .preset(preset)
        case .photo:
            // Nothing new was picked: keep the saved coat.
            if scan == nil, case .photo? = original { return original }
            return photoCoat.flatMap { library.saveCoatImage($0) }
        }
    }

    private func close() {
        library.tryOn = nil
        router.closeEditor()
    }
}
