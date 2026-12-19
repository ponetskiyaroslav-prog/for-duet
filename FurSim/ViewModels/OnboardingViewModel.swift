//
//  OnboardingViewModel.swift
//  FurSim
//

import Foundation
import Observation

@MainActor
@Observable
final class OnboardingViewModel {
    struct Page: Identifiable {
        let id: Int
        let symbol: String
        let title: String
        let text: String
    }

    let pages: [Page] = [
        Page(id: 0, symbol: "hand.raised.fill", title: "Pet a cat that purrs back",
             text: "Every single hair moves under your finger. Stroke along the fur and listen."),
        Page(id: 1, symbol: "camera.fill", title: "Bring your own cat",
             text: "Pick a photo of your cat and we grow its real coat, markings and all."),
        Page(id: 2, symbol: "headphones", title: "Made for calm",
             text: "Soft purring, gentle haptics and the hush of fur. Best with headphones.")
    ]

    var pageIndex = 0
    var catName = ""

    @ObservationIgnored private let settings: SettingsModel
    @ObservationIgnored private let library: CatLibrary
    @ObservationIgnored private let router: AppRouter

    init(settings: SettingsModel, library: CatLibrary, router: AppRouter) {
        self.settings = settings
        self.library = library
        self.router = router
        catName = library.selected.name
    }

    var isLastPage: Bool { pageIndex >= pages.count }

    func next() {
        if pageIndex < pages.count { pageIndex += 1 }
    }

    func finish() {
        let name = catName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { library.rename(library.selected.id, to: String(name.prefix(24))) }
        settings.hasCompletedOnboarding = true
        router.presentPaywall(.onboarding)
    }
}
