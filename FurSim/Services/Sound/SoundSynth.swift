import AVFoundation

/// What the synth should sound like right now. Written by the app, read by the audio thread.
/// Plain floats in fixed memory: no locks or allocations on the audio thread, and a value that is
/// one frame old does no harm.
final class SoundTargets: @unchecked Sendable {
    private let values: UnsafeMutablePointer<Float>

    init() {
        values = .allocate(capacity: 4)
        values.initialize(repeating: 0, count: 4)
    }

    deinit { values.deallocate() }

    /// Loudness of the purr, 0...1.
    var purr: Float { get { values[0] } set { values[0] = newValue } }
    /// Loudness of the hand or brush on the fur, 0...1.
    var stroke: Float { get { values[1] } set { values[1] = newValue } }
    /// 0 a soft hand ... 1 a crisp brush.
    var brightness: Float { get { values[2] } set { values[2] = newValue } }
    /// Where the finger is, -1 left ... 1 right.
    var pan: Float { get { values[3] } set { values[3] = newValue } }
}

/// Makes the sound of a cat from noise, sample by sample; there are no audio files.
///
/// The purr is a train of about 25 soft knocks a second (a cat's larynx opening) that ring through a
/// chest-like body, louder and faster on the in-breath. The body also rings at 200-500 Hz, so the purr
/// stays audible on an iPhone speaker, which can't play 25 Hz. Strokes are filtered noise with a grain
/// to it, placed left or right under the finger.
final class SoundSynth {
    static let breathLength: Float = 2.4     // seconds, in and out
    static let inhaleShare: Float = 0.45

    private let rate: Float
    private let targets: SoundTargets
    private var seed: UInt32 = 0x1234_5678

    // Purr
    private var purr: Float = 0
    private var breath: Float = 0
    private var phase: Float = 1
    private var beat: Float = 1              // strength of this knock
    private var pitch: Float = 25            // knocks a second, changes a little with each one
    private var chest: Resonator
    private var body: Resonator
    private var throat: Resonator
    private var air: Resonator

    // Stroke
    private var stroke: Float = 0
    private var brightness: Float = 0
    private var pan: Float = 0
    private var low: Float = 0
    private var rumble: Float = 0
    private var grain: Float = 0.5
    private var grainGoal: Float = 0.5
    private var grainLeft = 0

    init(sampleRate: Float, targets: SoundTargets) {
        rate = sampleRate
        self.targets = targets
        chest = Resonator(frequency: 92, q: 1.6, rate: sampleRate)
        body = Resonator(frequency: 205, q: 2.2, rate: sampleRate)
        throat = Resonator(frequency: 470, q: 1.8, rate: sampleRate)
        air = Resonator(frequency: 1_150, q: 0.8, rate: sampleRate)
    }

    private func noise() -> Float {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Float(seed >> 8) / 8_388_608 - 1
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, count: Int) {
        let purrGoal = targets.purr
        let strokeGoal = targets.stroke
        let brightnessGoal = targets.brightness
        let panGoal = min(max(targets.pan, -1), 1) * 0.7
        let slow = 1 / (0.35 * rate), quick = 1 / (0.03 * rate), glide = 1 / (0.08 * rate)

        for i in 0..<count {
            // Purr
            purr += (purrGoal - purr) * slow
            var voice: Float = 0
            if purr > 0.0005 {
                breath += 1 / (rate * Self.breathLength)
                if breath >= 1 { breath -= 1 }
                let inhale = breath < Self.inhaleShare
                let part = inhale ? breath / Self.inhaleShare : (breath - Self.inhaleShare) / (1 - Self.inhaleShare)
                let swell = 0.35 + 0.65 * sinf(.pi * part).squareRoot()
                phase += pitch / rate
                if phase >= 1 {
                    phase -= 1
                    beat = 0.85 + 0.15 * noise()
                    pitch = (inhale ? 26.5 : 23.5) * (1 + 0.025 * noise())
                }
                let knock = expf(-phase * 6.5) * beat
                let n = noise()
                let hit = knock * (0.45 + 0.75 * n)
                voice = chest.run(hit) * 1.4 + body.run(hit) * 2.6 + throat.run(hit) * (inhale ? 2.0 : 1.5)
                voice += air.run(n) * 0.035 * swell * (inhale ? 1 : 0.7)
                voice *= swell * purr * 1.5
            }

            // Stroke
            stroke += (strokeGoal - stroke) * quick
            brightness += (brightnessGoal - brightness) * glide
            pan += (panGoal - pan) * glide
            var hush: Float = 0
            if stroke > 0.0005 {
                if grainLeft <= 0 {
                    grainLeft = Int(rate * (0.012 + 0.02 * abs(noise())))
                    grainGoal = 0.62 + 0.38 * noise()
                }
                grainLeft -= 1
                grain += (grainGoal - grain) * glide * 4
                low += (noise() - low) * (0.035 + brightness * 0.20)
                rumble += (low - rumble) * 0.012
                hush = (low - rumble) * grain * stroke * (0.95 - 0.30 * brightness)
            }

            left[i] = softClip(voice + hush * (1 - max(pan, 0)))
            right[i] = softClip(voice + hush * (1 + min(pan, 0)))
        }
    }

    /// Keeps loud moments round instead of cracking.
    private func softClip(_ x: Float) -> Float { x / (1 + abs(x) * 0.6) }
}

/// A band-pass filter that rings at one frequency.
struct Resonator {
    private let b0: Float, a1: Float, a2: Float
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0

    init(frequency: Float, q: Float, rate: Float) {
        let w = 2 * Float.pi * frequency / rate
        let alpha = sinf(w) / (2 * q)
        let a0 = 1 + alpha
        b0 = alpha / a0
        a1 = -2 * cosf(w) / a0
        a2 = (1 - alpha) / a0
    }

    mutating func run(_ x: Float) -> Float {
        let y = b0 * (x - x2) - a1 * y1 - a2 * y2
        x2 = x1
        x1 = x
        y2 = y1
        y1 = y
        return y
    }
}
