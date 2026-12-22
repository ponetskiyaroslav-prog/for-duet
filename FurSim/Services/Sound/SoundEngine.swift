import AVFoundation

/// Sound and vibration of the cat. The audio engine runs while the app is on screen, so the first
/// stroke is heard at once and starting it never costs the fur a frame. Everything slow happens
/// on a queue of its own.
final class SoundEngine: @unchecked Sendable {
    struct Mix: Equatable {
        /// 0...1, already multiplied by the volume setting.
        var purr: Float = 0
        /// How strong the purr feels in the hand, 0...1.
        var vibration: Float = 0
        /// Finger speed, cm/s.
        var strokeSpeed: Float = 0
        var isBrush = false
        /// -1 left ... 1 right
        var pan: Float = 0
    }

    private let queue = DispatchQueue(label: "fursim.sound", qos: .userInitiated)
    private let targets = SoundTargets()
    private let haptics: PurrHaptics
    private var engine: AVAudioEngine?
    private var observers: [NSObjectProtocol] = []
    private var sentVibration: Float = -1

    init() {
        haptics = PurrHaptics(queue: queue)
    }

    // MARK: Life cycle

    func start(playInSilentMode: Bool) {
        queue.async { [self] in
            configureSession(playInSilentMode)
            startEngine()
            haptics.start()
            sentVibration = -1
        }
    }

    func stop() {
        targets.purr = 0
        targets.stroke = 0
        queue.async { [self] in
            haptics.stop()
            stopEngine()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func setPlayInSilentMode(_ on: Bool) {
        queue.async { [self] in configureSession(on) }
    }

    // MARK: Mix

    /// Call every frame. Costs four memory writes; the vibration is updated only when it changes.
    func update(_ mix: Mix) {
        targets.purr = mix.purr
        targets.stroke = min(mix.strokeSpeed / 40, 1)
        targets.brightness = mix.isBrush ? 1 : 0.15
        targets.pan = mix.pan

        if abs(mix.vibration - sentVibration) > 0.03 || (mix.vibration == 0 && sentVibration != 0) {
            sentVibration = mix.vibration
            queue.async { [self] in haptics.setLevel(mix.vibration) }
        }
        #if DEBUG
        AudioLog.shared?.append(mix)
        #endif
    }

    // MARK: Audio engine (on `queue`)

    private func configureSession(_ playInSilentMode: Bool) {
        let session = AVAudioSession.sharedInstance()
        // Both mix with the user's music.
        if playInSilentMode {
            try? session.setCategory(.playback, options: .mixWithOthers)
        } else {
            try? session.setCategory(.ambient)
        }
        try? session.setActive(true)
    }

    private func startEngine() {
        guard engine == nil else { return }
        let engine = AVAudioEngine()
        var sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        if sampleRate <= 0 { sampleRate = 48_000 }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }

        let synth = SoundSynth(sampleRate: Float(sampleRate), targets: targets)
        let node = AVAudioSourceNode(format: format) { _, _, frames, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            synth.render(left: left, right: right, count: Int(frames))
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return     // tried again when the app becomes active or the route changes
        }
        self.engine = engine
        observe(engine)
    }

    private func stopEngine() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        engine?.stop()
        engine = nil
    }

    /// Plugging in headphones stops the engine, and so does a phone call. Without this the cat
    /// would stay silent until the next launch.
    private func observe(_ engine: AVAudioEngine) {
        let center = NotificationCenter.default
        let restart: @Sendable () -> Void = { [weak self] in
            self?.queue.async {
                guard let self, self.engine != nil else { return }
                self.stopEngine()
                try? AVAudioSession.sharedInstance().setActive(true)
                self.startEngine()
            }
        }
        observers = [
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in restart() },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                if type == AVAudioSession.InterruptionType.ended.rawValue { restart() }
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil) { _ in restart() }
        ]
    }
}

#if DEBUG
/// `-audioLog YES`: writes what the synth was asked to play to Documents/audio-log.csv, one line per
/// frame, so CI can add the sound to videos recorded without it.
final class AudioLog {
    static let shared = LaunchOptions.flag("audioLog") ? AudioLog() : nil

    private let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("audio-log.csv")
    private var text = "time,purr,stroke,brightness,pan\n"
    private var frame = 0

    func append(_ mix: SoundEngine.Mix) {
        text += String(format: "%.4f,%.4f,%.4f,%.2f,%.3f\n", Double(frame) / 60, mix.purr,
                       min(mix.strokeSpeed / 40, 1), mix.isBrush ? 1 : 0.15, mix.pan)
        frame += 1
        if frame % 60 == 0 { try? text.write(to: url, atomically: true, encoding: .utf8) }
    }
}
#endif
