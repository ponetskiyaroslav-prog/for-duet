//
//  PurrEngine.swift
//  FurSim
//
//  Procedural purring: a low rumble made of ~25 Hz noise bursts with an
//  inhale/exhale rhythm (sound), plus a matching haptic pattern.
//  The sound uses the .ambient session, so it is silent when the ring/silent switch is off;
//  the haptics still work.
//

import AVFoundation
import CoreHaptics
import QuartzCore

/// Value shared with the audio thread. A torn read of a Float is harmless here.
private final class PurrTarget {
    var level: Float = 0
}

final class PurrEngine {

    private let audioEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let target = PurrTarget()
    private var audioRunning = false
    private var lastAudible: CFTimeInterval = 0

    private var hapticEngine: CHHapticEngine?
    private var hapticPlayer: CHHapticAdvancedPatternPlayer?
    private var hapticPlaying = false
    private var lastSentIntensity: Float = -1

    private static let cycle: Double = 2.4        // one inhale + exhale
    private static let inhaleShare: Double = 0.45

    init() {
        setupAudio()
        setupHaptics()
    }

    /// 0...1. Call every frame from the main thread.
    func setLevel(_ level: Float) {
        target.level = level
        let now = CACurrentMediaTime()
        if level > 0.01 { lastAudible = now }

        if level > 0.02 && !audioRunning {
            do {
                try audioEngine.start()
                audioRunning = true
            } catch {
                audioRunning = false
            }
        } else if audioRunning && level <= 0.01 && now - lastAudible > 2.0 {
            audioEngine.pause()
            audioRunning = false
        }

        updateHaptics(level)
    }

    // MARK: Audio

    private func setupAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)

        var sampleRate = audioEngine.outputNode.outputFormat(forBus: 0).sampleRate
        if sampleRate <= 0 { sampleRate = 48_000 }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }

        let synth = PurrSynth(sampleRate: Float(sampleRate),
                              target: target,
                              cycleLength: Float(Self.cycle),
                              inhaleShare: Float(Self.inhaleShare))
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            synth.render(frameCount: Int(frameCount), into: audioBufferList)
            return noErr
        }
        audioEngine.attach(node)
        audioEngine.connect(node, to: audioEngine.mainMixerNode, format: format)
        audioEngine.prepare()
        sourceNode = node
    }

    // MARK: Haptics

    private func setupHaptics() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.stoppedHandler = { [weak self] _ in
                DispatchQueue.main.async { self?.hapticPlaying = false }
            }
            engine.resetHandler = { [weak self] in
                DispatchQueue.main.async {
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

/// DSP state for the purr. Lives on the audio render thread.
private final class PurrSynth {
    private let sr: Float
    private let target: PurrTarget
    private let cycleLength: Float
    private let inhaleShare: Float

    private var phase: Float = 0
    private var cyclePos: Float = 0
    private var lp1: Float = 0
    private var lp2: Float = 0
    private var level: Float = 0
    private var seed: UInt32 = 0x1234_5678

    init(sampleRate: Float, target: PurrTarget, cycleLength: Float, inhaleShare: Float) {
        self.sr = sampleRate
        self.target = target
        self.cycleLength = cycleLength
        self.inhaleShare = inhaleShare
    }

    func render(frameCount: Int, into audioBufferList: UnsafeMutablePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
        let goal = target.level
        for frame in 0..<frameCount {
            level += (goal - level) * 0.00006

            cyclePos += 1 / (sr * cycleLength)
            if cyclePos >= 1 { cyclePos -= 1 }
            let inhale = cyclePos < inhaleShare
            let rate: Float = inhale ? 23 : 26
            phase += rate / sr
            if phase >= 1 { phase -= 1 }

            // One burst per cycle of the larynx.
            let s = max(0, sinf(2 * .pi * phase))
            let pulse = s * s * s

            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Float(seed >> 8) / Float(1 << 24) * 2 - 1
            lp1 += (noise - lp1) * 0.05
            lp2 += (lp1 - lp2) * 0.08

            let env: Float
            if inhale {
                env = 0.55 + 0.45 * sinf(.pi * cyclePos / inhaleShare)
            } else {
                env = 0.75 + 0.25 * sinf(.pi * (cyclePos - inhaleShare) / (1 - inhaleShare))
            }
            let tone = sinf(2 * .pi * phase * 4) * 0.12
            let sample = (lp2 * 7 + tone) * pulse * env * level * 0.9

            for buffer in buffers {
                guard let data = buffer.mData else { continue }
                data.assumingMemoryBound(to: Float.self)[frame] = sample
            }
        }
    }
}
