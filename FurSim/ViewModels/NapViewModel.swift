import Foundation
import Observation
import UIKit

/// The cat falls asleep on you: it keeps purring without petting, the screen goes dark, and the purr
/// fades out at the end.
@MainActor
@Observable
final class NapViewModel {
    static let lengths = [10, 20, 30]           // minutes

    private(set) var endsAt: Date?
    private(set) var remaining: TimeInterval = 0

    @ObservationIgnored private let library: CatLibrary
    @ObservationIgnored private let settings: SettingsModel
    @ObservationIgnored private let sound: SoundEngine
    @ObservationIgnored private let renderer: FurRenderer?
    @ObservationIgnored private let router: AppRouter
    @ObservationIgnored private var task: Task<Void, Never>?

    init(library: CatLibrary, settings: SettingsModel, sound: SoundEngine, renderer: FurRenderer?, router: AppRouter) {
        self.library = library
        self.settings = settings
        self.sound = sound
        self.renderer = renderer
        self.router = router
    }

    var catName: String { library.selected.name }
    var isSleeping: Bool { endsAt != nil }

    /// "18:05"
    var clock: String {
        let s = max(0, Int(remaining.rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    func start(minutes: Int) {
        let end = Date().addingTimeInterval(Double(minutes) * 60)
        endsAt = end
        remaining = end.timeIntervalSinceNow
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            // Leave the fur on screen while it darkens, then stop drawing to save the battery.
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { renderer?.setRunning(false) }
            while !Task.isCancelled {
                remaining = end.timeIntervalSinceNow
                guard remaining > 0 else { break }
                let level = Self.purr(remaining: remaining)
                let s = settings.settings
                sound.update(SoundEngine.Mix(purr: level * Float(s.purrVolume), vibration: s.haptics ? level : 0))
                try? await Task.sleep(for: .seconds(1))
            }
            if !Task.isCancelled { wake() }
        }
    }

    /// Calm from the start and fading during the last two minutes.
    static func purr(remaining: TimeInterval) -> Float {
        Float(min(max(remaining / 120, 0), 1)) * 0.65
    }

    func wake() {
        task?.cancel()
        task = nil
        endsAt = nil
        UIApplication.shared.isIdleTimerDisabled = false
        renderer?.setRunning(true)
        router.isNapping = false
    }
}
