import CoreGraphics
import Foundation
import Observation
import simd

/// The main screen: connects the fingers on the fur with the cat's mood, the sound and the bond.
@MainActor
@Observable
final class PettingViewModel {
    enum Toast: Equatable {
        case bond(level: Int)
        case favoriteSpot
    }

    struct Heart: Identifiable, Equatable {
        let id: Int
        let point: CGPoint
    }

    // MARK: For the view

    private(set) var tool = FurTool.hand
    var strength = 0.5
    /// 0...1, rounded so the view redraws only when something visible changes.
    private(set) var purr = 0.0
    /// The controls step back while the user pets.
    private(set) var areControlsHidden = false
    private(set) var toast: Toast?
    private(set) var hearts: [Heart] = []

    var cat: CatProfile { library.selected }
    var catSwatch: CGImage? { gallery.swatch(of: library.selected.coat) }
    var isPremium: Bool { subscriptions.isPremium }

    // MARK: Dependencies

    @ObservationIgnored let renderer: FurRenderer?
    @ObservationIgnored private let sound: SoundEngine
    @ObservationIgnored private let library: CatLibrary
    @ObservationIgnored private let gallery: CoatGallery
    @ObservationIgnored private let settings: SettingsModel
    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let router: AppRouter

    // MARK: Between frames

    @ObservationIgnored private var mood = CatMood()
    @ObservationIgnored private var touchTime: Float = 0
    @ObservationIgnored private var bondSeen: (cat: UUID, level: Int)
    @ObservationIgnored private var heartCount = 0
    @ObservationIgnored private var hasDressed = false
    @ObservationIgnored private let demoPath = LaunchOptions.flag("demo")
        ? StrokePath.named(LaunchOptions.string("demoPattern") ?? "") : nil

    init(renderer: FurRenderer?, sound: SoundEngine, library: CatLibrary, gallery: CoatGallery,
         settings: SettingsModel, subscriptions: SubscriptionService, router: AppRouter) {
        self.renderer = renderer
        self.sound = sound
        self.library = library
        self.gallery = gallery
        self.settings = settings
        self.subscriptions = subscriptions
        self.router = router
        bondSeen = (library.selected.id, library.selected.bondLevel)

        if let raw = LaunchOptions.number("tool"), let t = FurTool(rawValue: Int(raw)) { tool = t }
        if let s = LaunchOptions.number("strength") { strength = min(max(s, 0), 1) }

        dress()
        renderer?.onFrame = { [weak self] frame in self?.handle(frame) }
    }

    // MARK: Intents

    func select(_ newTool: FurTool) {
        guard !newTool.isPremium || subscriptions.isPremium else {
            router.presentPaywall(.brush) { [weak self] in self?.tool = newTool }
            return
        }
        tool = newTool
    }

    func combBack() { renderer?.combBack() }
    func openCats() { router.sheet = .cats }
    func openSettings() { router.sheet = .settings }

    func startNap() {
        guard subscriptions.isPremium else {
            router.presentPaywall(.nap) { [weak self] in self?.router.isNapping = true }
            return
        }
        router.isNapping = true
    }

    func dismissToast() { toast = nil }
    func removeHeart(_ id: Int) { hearts.removeAll { $0.id == id } }

    /// For VoiceOver, where stroking with a finger isn't possible.
    func strokeOnce() {
        for _ in 0..<60 {
            _ = mood.update(CatMood.Stroke(isTouching: true, speed: 6, alongGrain: 1), tool: .hand, dt: 1 / 60)
        }
        library.addPetting(seconds: 3)
    }

    // MARK: Every frame

    private func handle(_ frame: FurFrame) {
        let settings = self.settings.settings
        let premium = subscriptions.isPremium
        if tool.isPremium && !premium { tool = .hand }

        // What the cat behind the current screen is doing.
        var shownTool = tool
        var path = demoPath
        var showsFinger = LaunchOptions.flag("showTouch")
        if let reason = router.paywall {
            path = .above
            shownTool = reason == .brush ? .brush : .hand
        } else if isTeaching {
            path = .lesson
            showsFinger = true
        }
        renderer?.autoStroke = path
        renderer?.showsAutoFinger = showsFinger

        // Mood
        let spot = library.selected.favoriteSpot
        let onSpot = frame.isTouchedByUser && simd_distance(frame.skin, spot) < CatProfile.favoriteSpotRadius
        let isDelighted = mood.update(CatMood.Stroke(isTouching: frame.isTouched, speed: frame.speed,
                                                     alongGrain: frame.alongGrain, onFavoriteSpot: onSpot),
                                      tool: shownTool, dt: frame.duration)
        if isDelighted { delight(at: frame.screen) }

        // Fur
        dress()
        renderer?.look = FurLook(tool: shownTool, strength: Float(router.paywall == nil ? strength : 0.6),
                                 lengthScale: Float(settings.furLength),
                                 quality: settings.quality.isPremium && !premium ? .balanced : settings.quality,
                                 tiltGravity: settings.tiltGravity,
                                 breathing: settings.breathing && !LaunchOptions.flag("noBreathing"),
                                 purr: mood.purr)

        // Sound
        sound.update(SoundEngine.Mix(purr: mood.purr * Float(settings.purrVolume),
                                     vibration: settings.haptics ? mood.purr : 0,
                                     strokeSpeed: settings.strokeSounds && frame.isTouched ? frame.speed : 0,
                                     isBrush: shownTool == .brush, pan: frame.pan))

        // Bond
        if frame.isTouchedByUser {
            touchTime += frame.duration
            library.addPetting(seconds: Double(frame.duration))
        } else {
            touchTime = 0
        }
        checkBond()

        // The view
        let shownPurr = Double((mood.purr * 20).rounded()) / 20
        if purr != shownPurr { purr = shownPurr }
        let hide = settings.hideControlsWhilePetting && touchTime > 0.6
        if areControlsHidden != hide { areControlsHidden = hide }
    }

    /// Set by the onboarding while it shows how to stroke.
    @ObservationIgnored var isTeaching = false

    private func dress() {
        let picture = library.tryOn ?? gallery.picture(of: library.selected.coat)
        renderer?.wear(picture, animated: hasDressed)
        hasDressed = true
    }

    private func delight(at point: CGPoint) {
        heartCount += 1
        hearts.append(Heart(id: heartCount, point: point))
        if !library.selected.favoriteSpotFound {
            library.markFavoriteSpotFound()
            toast = .favoriteSpot
        }
    }

    private func checkBond() {
        let cat = library.selected
        if cat.id != bondSeen.cat {
            bondSeen = (cat.id, cat.bondLevel)
        } else if cat.bondLevel > bondSeen.level {
            bondSeen.level = cat.bondLevel
            toast = .bond(level: cat.bondLevel)
        }
    }
}
