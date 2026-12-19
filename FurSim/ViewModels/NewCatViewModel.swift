//
//  NewCatViewModel.swift
//  FurSim
//
//  Adding a cat: a name and a coat, either a preset or grown from a photo of the user's cat.
//  The coat is previewed live on the fur behind the sheet.
//

import CoreGraphics
import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class NewCatViewModel {
    enum CoatChoice: Equatable {
        case preset(CoatPreset)
        case photo
    }

    enum ScanState: Equatable {
        case idle
        case scanning
        case ready
        case failed(String)
    }

    var name = ""
    private(set) var choice: CoatChoice = .preset(.ginger)
    private(set) var scanState: ScanState = .idle
    private(set) var cutout: CGImage?
    private(set) var coatTexture: CGImage?
    private(set) var scanNote: String?

    @ObservationIgnored private let library: CatLibrary
    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let router: AppRouter

    init(library: CatLibrary, subscriptions: SubscriptionService, router: AppRouter) {
        self.library = library
        self.subscriptions = subscriptions
        self.router = router
    }

    var isPremium: Bool { subscriptions.isPremium }

    var canSave: Bool {
        guard !trimmedName.isEmpty else { return false }
        if case .photo = choice { return scanState == .ready }
        return true
    }

    var saveTitle: String {
        if needsPremium && !isPremium { return "Unlock and save" }
        return "Save \(trimmedName.isEmpty ? "cat" : trimmedName)"
    }

    private var trimmedName: String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
    }

    private var needsPremium: Bool {
        switch choice {
        case .photo: return true
        case .preset(let p): return !p.isFree
        }
    }

    // MARK: Intents

    func choose(preset: CoatPreset) {
        choice = .preset(preset)
        library.previewCoat = (source: .preset(preset), image: nil)
    }

    func scan(_ image: UIImage) {
        choice = .photo
        scanState = .scanning
        scanNote = nil
        Task {
            do {
                let result = try await CoatExtractor.scan(image)
                cutout = result.cutout
                coatTexture = result.coatTexture
                scanState = .ready
                if !result.foundCat {
                    scanNote = "We couldn't spot a cat for sure, so we used the middle of the photo."
                } else if !result.usedSegmentation {
                    scanNote = "Found your cat. For the best result use a photo where the cat fills the frame."
                }
                library.previewCoat = (source: .photo(fileName: "preview"), image: Optional(result.coatTexture))
            } catch {
                scanState = .failed(error.localizedDescription)
            }
        }
    }

    func save() {
        guard canSave else { return }
        if needsPremium && !isPremium {
            router.presentPaywall(choice == .photo ? .photoCoat : .premiumCoat)
            return
        }
        let coat: CoatSource
        switch choice {
        case .preset(let p):
            coat = .preset(p)
        case .photo:
            guard let texture = coatTexture, let file = library.saveCoatImage(texture) else {
                scanState = .failed("Couldn't save the coat. Please try again.")
                return
            }
            coat = .photo(fileName: file)
        }
        library.previewCoat = nil
        library.add(CatProfile(name: trimmedName, coat: coat))
        router.dismiss()
    }

    func cancel() {
        library.previewCoat = nil
        router.dismiss()
    }

    /// Called when the sheet disappears for any reason (swipe down, paywall replacing it).
    func sheetDidDisappear() {
        if case .paywall? = router.sheet {
            // Keep the preview behind the paywall so the user sees what they are buying.
            return
        }
        library.previewCoat = nil
    }
}
