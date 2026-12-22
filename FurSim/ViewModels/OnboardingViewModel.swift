import Foundation
import Observation

/// The first minute: pet the cat until it purrs, name it, and give it your own cat's fur.
@MainActor
@Observable
final class OnboardingViewModel {
    enum Step: Int, CaseIterable { case pet, name, photo }

    private(set) var step = Step.pet
    var name: String

    @ObservationIgnored private let settings: SettingsModel
    @ObservationIgnored private let library: CatLibrary
    @ObservationIgnored private let petting: PettingViewModel
    @ObservationIgnored private let router: AppRouter

    init(settings: SettingsModel, library: CatLibrary, petting: PettingViewModel, router: AppRouter) {
        self.settings = settings
        self.library = library
        self.petting = petting
        self.router = router
        name = library.selected.name
        if let raw = LaunchOptions.number("onboardingStep"), let s = Step(rawValue: Int(raw)) { step = s }
        petting.isTeaching = step == .pet
    }

    /// 0...1 while the user is learning to pet.
    var purr: Double { petting.purr }
    var catName: String { library.selected.name }

    /// The lesson is over when the cat purrs from the user's own strokes.
    var isLessonDone: Bool { step == .pet && petting.cat.bondSeconds >= 2 && petting.purr >= 0.5 }

    func next() {
        switch step {
        case .pet:
            petting.isTeaching = false
            step = .name
        case .name:
            if let clean = CatProfile.cleanName(name) { library.rename(library.selected.id, to: clean) }
            step = .photo
        case .photo:
            finish()
        }
    }

    /// Their own cat first: the paywall comes when they want to keep its fur.
    func usePhoto() {
        settings.hasCompletedOnboarding = true
        router.openEditor(.existing(library.selected.id))
    }

    func finish() {
        petting.isTeaching = false
        settings.hasCompletedOnboarding = true
        router.presentPaywall(.welcome)
    }
}
