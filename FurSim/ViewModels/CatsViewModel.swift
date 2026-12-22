import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class CatsViewModel {
    /// The cat waiting for "are you sure?".
    var catToDelete: CatProfile?

    @ObservationIgnored private let library: CatLibrary
    @ObservationIgnored private let gallery: CoatGallery
    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let router: AppRouter

    init(library: CatLibrary, gallery: CoatGallery, subscriptions: SubscriptionService, router: AppRouter) {
        self.library = library
        self.gallery = gallery
        self.subscriptions = subscriptions
        self.router = router
    }

    var cats: [CatProfile] { library.cats }
    var canDelete: Bool { library.cats.count > 1 }
    var isFull: Bool { subscriptions.isPremium && library.cats.count >= CatLibrary.premiumLimit }

    func isSelected(_ cat: CatProfile) -> Bool { cat.id == library.selectedID }
    func isLocked(_ cat: CatProfile) -> Bool { cat.coat.isPremium && !subscriptions.isPremium && !isSelected(cat) }
    func swatch(of cat: CatProfile) -> CGImage? { gallery.swatch(of: cat.coat) }

    func select(_ cat: CatProfile) {
        guard !isLocked(cat) else {
            // Show the cat behind the paywall.
            library.tryOn = gallery.picture(of: cat.coat)
            router.presentPaywall(.premiumCoat) { [library] in library.select(cat.id) }
            return
        }
        library.select(cat.id)
        router.sheet = nil
    }

    func addCat() {
        guard subscriptions.isPremium || library.cats.count < CatLibrary.freeLimit else {
            router.presentPaywall(.moreCats) { [router] in router.openEditor(.newCat) }
            return
        }
        guard !isFull else { return }
        router.openEditor(.newCat)
    }

    func edit(_ cat: CatProfile) {
        library.select(cat.id)
        router.openEditor(.existing(cat.id))
    }

    func confirmDelete() {
        if let cat = catToDelete { library.delete(cat.id) }
        catToDelete = nil
    }
}
