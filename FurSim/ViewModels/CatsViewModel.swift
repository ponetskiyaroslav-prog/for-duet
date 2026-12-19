//
//  CatsViewModel.swift
//  FurSim
//

import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class CatsViewModel {
    @ObservationIgnored private let library: CatLibrary
    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let router: AppRouter

    var renamingCat: CatProfile?
    var renameText = ""

    init(library: CatLibrary, subscriptions: SubscriptionService, router: AppRouter) {
        self.library = library
        self.subscriptions = subscriptions
        self.router = router
    }

    var cats: [CatProfile] { library.cats }
    var selectedID: UUID { library.selectedID }
    var canDelete: Bool { library.cats.count > 1 }

    func coatImage(for cat: CatProfile) -> CGImage? {
        library.coatImage(for: cat.coat)
    }

    func select(_ cat: CatProfile) {
        if cat.coat.needsPremium && !subscriptions.isPremium {
            router.presentPaywall(cat.coat.shaderIndex == CoatSource.photoShaderIndex ? .photoCoat : .premiumCoat)
            return
        }
        library.select(cat.id)
        router.dismiss()
    }

    func addCat() {
        let limit = subscriptions.isPremium ? CatLibrary.premiumCatLimit : CatLibrary.freeCatLimit
        if library.cats.count >= limit {
            if subscriptions.isPremium { return }
            router.presentPaywall(.secondCat)
            return
        }
        router.show(.newCat)
    }

    func startRename(_ cat: CatProfile) {
        renamingCat = cat
        renameText = cat.name
    }

    func commitRename() {
        guard let cat = renamingCat else { return }
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { library.rename(cat.id, to: String(name.prefix(24))) }
        renamingCat = nil
    }

    func delete(_ cat: CatProfile) {
        library.delete(cat.id)
    }
}
