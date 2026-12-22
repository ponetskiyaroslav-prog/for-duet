import CoreHaptics

/// The purr you feel: the same 25 knocks a second and the same breathing as `SoundSynth`.
/// Not thread safe; `SoundEngine` calls it on its own queue.
final class PurrHaptics {
    private let queue: DispatchQueue
    private var engine: CHHapticEngine?
    private var player: CHHapticAdvancedPatternPlayer?
    private var isPlaying = false
    private var sentLevel: Float = -1

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    func start() {
        guard engine == nil, CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine = try? CHHapticEngine() else { return }
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        engine.stoppedHandler = { [weak self] _ in
            self?.queue.async { self?.isPlaying = false }
        }
        engine.resetHandler = { [weak self] in
            // The haptic server restarted: players made before are gone.
            self?.queue.async {
                self?.isPlaying = false
                self?.player = nil
            }
        }
        self.engine = engine
    }

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        isPlaying = false
        player = nil
        engine?.stop()
        engine = nil
    }

    func setLevel(_ level: Float) {
        guard let engine else { return }
        if level <= 0.02 {
            if isPlaying { try? player?.stop(atTime: CHHapticTimeImmediate) }
            isPlaying = false
            return
        }
        do {
            if !isPlaying {
                try engine.start()
                if player == nil { player = try Self.makePlayer(engine) }
                try player?.start(atTime: CHHapticTimeImmediate)
                isPlaying = true
                sentLevel = -1
            }
            guard abs(level - sentLevel) > 0.03 else { return }
            sentLevel = level
            let intensity = CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: level, relativeTime: 0)
            try player?.sendParameters([intensity], atTime: CHHapticTimeImmediate)
        } catch {
            isPlaying = false
            player = nil
        }
    }

    private static func makePlayer(_ engine: CHHapticEngine) throws -> CHHapticAdvancedPatternPlayer {
        let length = Double(SoundSynth.breathLength)
        let inhaleEnd = length * Double(SoundSynth.inhaleShare)
        var events = [CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.18),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0)
        ], relativeTime: 0, duration: length)]

        var t = 0.0
        while t < length {
            let inhale = t < inhaleEnd
            let part = inhale ? t / inhaleEnd : (t - inhaleEnd) / (length - inhaleEnd)
            let strength = (inhale ? 0.45 : 0.55) + 0.4 * sin(.pi * part)
            events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(strength)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.08)
            ], relativeTime: t))
            t += 1 / (inhale ? 26.5 : 23.5)
        }

        let player = try engine.makeAdvancedPlayer(with: CHHapticPattern(events: events, parameters: []))
        player.loopEnabled = true
        player.loopEnd = length
        return player
    }
}
