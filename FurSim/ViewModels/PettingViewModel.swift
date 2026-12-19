//
//  PettingViewModel.swift
//  FurSim
//
//  The main screen: drives the fur engine, the cat's mood (purring), sounds and bond time.
//

import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class PettingViewModel {
    // MARK: State for the view

    var tool: FurTool = .hand
    var strength: Double = 0.5
    private(set) var purr: Double = 0
    private(set) var isTouching = false
    /// Controls fade out while the user pets (if enabled in settings).
    private(set) var controlsDimmed = false
    private(set) var bondLevelUp: Int?

    var isMetalAvailable: Bool { renderer != nil }
    var cat: CatProfile { library.selected }
    var catCoatImage: CGImage? { library.coatImage(for: library.selected.coat) }
    var isPremium: Bool { subscriptions.isPremium }

    // MARK: Dependencies

    @ObservationIgnored let renderer: FurRenderer?
    @ObservationIgnored private let sound: SoundscapeEngine
    @ObservationIgnored private let library: CatLibrary
    @ObservationIgnored private let settings: SettingsModel
    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let router: AppRouter

    // MARK: Internal

    @ObservationIgnored private var mood = CatMood()
    @ObservationIgnored private var appliedCoat: CoatSource?
    @ObservationIgnored private var appliedPreviewImage: CGImage?
    @ObservationIgnored private var touchTime: Float = 0
    @ObservationIgnored private var lastPublish: Float = 0
    @ObservationIgnored private var clock: Float = 0
    @ObservationIgnored private var lastBondLevel = 0
    /// `-keepControls YES` launch argument keeps the controls visible while petting (CI screenshots).
    @ObservationIgnored private let keepControls = UserDefaults.standard.bool(forKey: "keepControls")
    /// `-noBreathing YES` launch argument (CI motion checks).
    @ObservationIgnored private let noBreathing = UserDefaults.standard.bool(forKey: "noBreathing")

    init(renderer: FurRenderer?, sound: SoundscapeEngine, library: CatLibrary, settings: SettingsModel,
         subscriptions: SubscriptionService, router: AppRouter) {
        self.renderer = renderer
        self.sound = sound
        self.library = library
        self.settings = settings
        self.subscriptions = subscriptions
        self.router = router

        let defaults = UserDefaults.standard
        if defaults.object(forKey: "tool") != nil, let t = FurTool(rawValue: defaults.integer(forKey: "tool")) {
            tool = t
        }
        if defaults.object(forKey: "strength") != nil {
            strength = min(max(defaults.double(forKey: "strength"), 0), 1)
        }
        lastBondLevel = library.selected.bondLevel

        renderer?.onFrame = { [weak self] stats in
            self?.handleFrame(stats)
        }
    }

    // MARK: Intents

    func select(tool newTool: FurTool) {
        if newTool.isPremium && !subscriptions.isPremium {
            router.presentPaywall(.brush)
            return
        }
        tool = newTool
    }

    func resetFur() {
        renderer?.resetFur()
    }

    func openCats() { router.show(.cats) }
    func openSettings() { router.show(.settings) }

    func dismissBondLevelUp() { bondLevelUp = nil }

    // MARK: Frame loop

    private func handleFrame(_ stats: FurFrameStats) {
        let dt = stats.frameDuration
        clock += dt

        // A Premium tool chosen before the subscription expired falls back to the hand.
        if tool.isPremium && !subscriptions.isPremium { tool = .hand }

        mood.update(isTouching: stats.isTouching, strokeSpeed: stats.strokeSpeed,
                    alongGrain: stats.alongGrain, tool: tool, dt: dt)

        let s = settings.settings
        applyCoatIfNeeded()
        renderer?.parameters = FurRenderParameters(
            tool: tool,
            strength: Float(strength),
            lengthScale: Float(s.furLength),
            coatIndex: (library.previewCoat?.source ?? library.selected.coat).shaderIndex,
            quality: s.quality == .dense && !subscriptions.isPremium ? .balanced : s.quality,
            tiltGravity: s.tiltGravity,
            breathing: s.breathing && !noBreathing,
            purr: mood.purr)

        sound.hapticsEnabled = s.haptics
        sound.strokeSoundsEnabled = s.strokeSounds
        sound.purrVolume = Float(s.purrVolume)
        sound.audioLogTime = renderer?.captureTime
        sound.update(purr: mood.purr, strokeSpeed: stats.isTouching ? stats.strokeSpeed : 0, tool: tool)

        if stats.isTouching {
            touchTime += dt
            library.addBond(seconds: Double(dt))
        } else {
            touchTime = 0
        }

        // Publish UI state ~10 times a second, not every frame.
        if clock - lastPublish > 0.1 {
            lastPublish = clock
            let newPurr = Double(mood.purr)
            if abs(newPurr - purr) > 0.02 || (newPurr == 0 && purr != 0) { purr = newPurr }
            if isTouching != stats.isTouching { isTouching = stats.isTouching }
            let dim = s.hideControlsWhilePetting && touchTime > 0.6 && !keepControls
            if controlsDimmed != dim { controlsDimmed = dim }

            let level = library.selected.bondLevel
            if level > lastBondLevel { bondLevelUp = level }
            lastBondLevel = level
        }
    }

    private func applyCoatIfNeeded() {
        guard let renderer else { return }
        if let preview = library.previewCoat {
            if appliedCoat != preview.source || appliedPreviewImage !== preview.image {
                renderer.setPhotoCoat(preview.image)
                appliedCoat = preview.source
                appliedPreviewImage = preview.image
            }
            return
        }
        let coat = library.selected.coat
        if appliedCoat != coat || appliedPreviewImage != nil {
            renderer.setPhotoCoat(library.coatImage(for: coat))
            appliedCoat = coat
            appliedPreviewImage = nil
            lastBondLevel = library.selected.bondLevel
        }
    }

    func appDidEnterBackground() {
        sound.silence()
        library.flush()
    }
}
