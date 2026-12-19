//
//  SoundscapeEngine.swift
//  FurSim
//
//  ASMR sound and haptics, all procedural (no audio files):
//  - purr: ~25 Hz noise bursts with an inhale/exhale rhythm, plus a matching haptic pattern;
//  - strokes: soft filtered noise that follows finger speed (brighter for the brush).
//  Uses the .ambient session: it mixes with music and respects the silent switch.
//

import AVFoundation
import CoreHaptics
import QuartzCore

/// Values shared with the audio thread. A torn read of a Float is harmless here.
final class SoundscapeTargets {
    var purr: Float = 0
    var purrVolume: Float = 0.8
    var stroke: Float = 0
    var strokeBrightness: Float = 0.3
}

@MainActor
final class SoundscapeEngine {

    private let audioEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let targets = SoundscapeTargets()
    private var audioRunning = false
    private var lastAudible: CFTimeInterval = 0

    private var hapticEngine: CHHapticEngine?
    private var hapticPlayer: CHHapticAdvancedPatternPlayer?
    private var hapticPlaying = false
    private var lastSentIntensity: Float = -1

    var hapticsEnabled = true
    var strokeSoundsEnabled = true
    var purrVolume: Float = 0.8 {
        didSet { targets.purrVolume = purrVolume }
    }

    /// `-audioLog YES` launch argument: writes what the synth is asked to play, frame by frame, to
    /// Documents/audio-log.csv. Simulator screen recordings have no sound, so CI re-renders it from this log.
    private let audioLogURL: URL? = UserDefaults.standard.bool(forKey: "audioLog")
        ? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("audio-log.csv")
        : nil
    private var audioLog = "time,purr,purrVolume,stroke,brightness\n"
    private var audioLogFlushed: CFTimeInterval = 0
    /// With `-captureVideo YES` the view model sets this to the video time of the current frame,
    /// so the audio log lines up with Documents/capture.mp4 (time 0 = first video frame).
    var audioLogTime: Double?

    static let cycle: Double = 2.4        // one inhale + exhale
    static let inhaleShare: Double = 0.45

    init() {
        setupAudio()
        setupHaptics()
    }

    /// Call every frame. `purr` 0...1, `strokeSpeed` cm/s.
    func update(purr: Float, strokeSpeed: Float, tool: FurTool) {
        targets.purr = purr
        let stroke = strokeSoundsEnabled ? min(strokeSpeed / 40, 1) : 0
        targets.stroke = stroke
        targets.strokeBrightness = tool == .brush ? 0.85 : 0.3

        let audible = purr * purrVolume > 0.01 || stroke > 0.01
        let now = CACurrentMediaTime()
        if audible { lastAudible = now }

        if audible && !audioRunning {
            do {
                try audioEngine.start()
                audioRunning = true
            } catch {
                audioRunning = false
            }
        } else if audioRunning && !audible && now - lastAudible > 2.0 {
            audioEngine.pause()
            audioRunning = false
        }

        updateHaptics(hapticsEnabled ? purr : 0)

        if let url = audioLogURL {
            audioLog += String(format: "%.4f,%.4f,%.3f,%.4f,%.3f\n", audioLogTime ?? Date().timeIntervalSince1970,
                               purr, purrVolume, stroke, targets.strokeBrightness)
            if now - audioLogFlushed > 0.5 {
                audioLogFlushed = now
                try? audioLog.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }

    func silence() {
        update(purr: 0, strokeSpeed: 0, tool: .hand)
    }

    // MARK: Audio

    private func setupAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)

        var sampleRate = audioEngine.outputNode.outputFormat(forBus: 0).sampleRate
        if sampleRate <= 0 { sampleRate = 48_000 }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }

        let synth = SoundscapeSynth(sampleRate: Float(sampleRate),
                                    targets: targets,
                                    cycleLength: Float(Self.cycle),
                                    inhaleShare: Float(Self.inhaleShare))
        let node = Self.makeSourceNode(format: format, synth: synth)
        audioEngine.attach(node)
        audioEngine.connect(node, to: audioEngine.mainMixerNode, format: format)
        audioEngine.prepare()
        sourceNode = node
    }

    /// Built outside the main actor so the render block is not main-actor isolated (it runs on the audio thread).
    nonisolated private static func makeSourceNode(format: AVAudioFormat, synth: SoundscapeSynth) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            synth.render(frameCount: Int(frameCount), into: audioBufferList)
            return noErr
        }
    }

    // MARK: Haptics

    private func setupHaptics() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.stoppedHandler = { [weak self] _ in
                Task { @MainActor in self?.hapticPlaying = false }
            }
            engine.resetHandler = { [weak self] in
                Task { @MainActor in
                    guard let self else { return }
                    self.hapticPlaying = false
                    try? self.hapticEngine?.start()
                    self.hapticPlayer = try? self.makePlayer()
                }
            }
            try engine.start()
            hapticEngine = engine
            hapticPlayer = try makePlayer()
        } catch {
            hapticEngine = nil
            hapticPlayer = nil
        }
    }

    private func makePlayer() throws -> CHHapticAdvancedPatternPlayer? {
        guard let engine = hapticEngine else { return nil }
        var events = [CHHapticEvent]()
        let inhaleEnd = Self.cycle * Self.inhaleShare
        var t = 0.0
        while t < Self.cycle {
            let inhale = t < inhaleEnd
            let rate = inhale ? 23.0 : 26.0
            let phase = inhale ? t / inhaleEnd : (t - inhaleEnd) / (Self.cycle - inhaleEnd)
            let env = inhale ? 0.45 + 0.4 * sin(.pi * phase) : 0.6 + 0.4 * sin(.pi * phase)
            events.append(CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(env)),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.08)
                ],
                relativeTime: t))
            t += 1 / rate
        }
        events.append(CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.18),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.0)
            ],
            relativeTime: 0,
            duration: Self.cycle))

        let pattern = try CHHapticPattern(events: events, parameters: [])
        let player = try engine.makeAdvancedPlayer(with: pattern)
        player.loopEnabled = true
        player.loopEnd = Self.cycle
        return player
    }

    private func updateHaptics(_ level: Float) {
        guard let player = hapticPlayer else { return }

        if level > 0.02 && !hapticPlaying {
            do {
                try hapticEngine?.start()
                try player.start(atTime: CHHapticTimeImmediate)
                hapticPlaying = true
                lastSentIntensity = -1
            } catch {
                hapticPlaying = false
            }
        } else if level <= 0.01 && hapticPlaying {
            try? player.stop(atTime: CHHapticTimeImmediate)
            hapticPlaying = false
            return
        }

        guard hapticPlaying, abs(level - lastSentIntensity) > 0.03 else { return }
        lastSentIntensity = level
        let param = CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: level, relativeTime: 0)
        try? player.sendParameters([param], atTime: CHHapticTimeImmediate)
    }
}

/// DSP state. Lives on the audio render thread.
final class SoundscapeSynth {
    private let sr: Float
    private let targets: SoundscapeTargets
    private let cycleLength: Float
    private let inhaleShare: Float

    private var phase: Float = 0
    private var cyclePos: Float = 0
    private var lp1: Float = 0
    private var lp2: Float = 0
    private var purr: Float = 0
    private var seed: UInt32 = 0x1234_5678

    // Stroke voice: band-limited noise
    private var stroke: Float = 0
    private var sLow: Float = 0
    private var sBand: Float = 0
    private var brightness: Float = 0.3

    init(sampleRate: Float, targets: SoundscapeTargets, cycleLength: Float, inhaleShare: Float) {
        self.sr = sampleRate
        self.targets = targets
        self.cycleLength = cycleLength
        self.inhaleShare = inhaleShare
    }

    private func noise() -> Float {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Float(seed >> 8) / Float(1 << 24) * 2 - 1
    }

    func render(frameCount: Int, into audioBufferList: UnsafeMutablePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
        let purrGoal = targets.purr * targets.purrVolume
        let strokeGoal = targets.stroke
        let brightGoal = targets.strokeBrightness

        for frame in 0..<frameCount {
            // --- purr ---
            purr += (purrGoal - purr) * 0.00006
            cyclePos += 1 / (sr * cycleLength)
            if cyclePos >= 1 { cyclePos -= 1 }
            let inhale = cyclePos < inhaleShare
            let rate: Float = inhale ? 23 : 26
            phase += rate / sr
            if phase >= 1 { phase -= 1 }
            let s = max(0, sinf(2 * .pi * phase))
            let pulse = s * s * s
            lp1 += (noise() - lp1) * 0.05
            lp2 += (lp1 - lp2) * 0.08
            let env: Float = inhale
                ? 0.55 + 0.45 * sinf(.pi * cyclePos / inhaleShare)
                : 0.75 + 0.25 * sinf(.pi * (cyclePos - inhaleShare) / (1 - inhaleShare))
            let tone = sinf(2 * .pi * phase * 4) * 0.12
            let purrSample = (lp2 * 7 + tone) * pulse * env * purr * 0.9

            // --- stroke (soft "shhh" of fur) ---
            stroke += (strokeGoal - stroke) * 0.0008
            brightness += (brightGoal - brightness) * 0.0005
            let cutoff = 0.02 + brightness * 0.12
            let n = noise()
            sLow += (n - sLow) * cutoff
            sBand += (sLow - sBand) * 0.01          // remove rumble: band = low - very low
            let strokeSample = (sLow - sBand) * stroke * 0.35

            let sample = purrSample + strokeSample
            for buffer in buffers {
                guard let data = buffer.mData else { continue }
                data.assumingMemoryBound(to: Float.self)[frame] = sample
            }
        }
    }
}
