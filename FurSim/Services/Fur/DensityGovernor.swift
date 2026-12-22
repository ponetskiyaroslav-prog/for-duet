import Foundation

/// Watches how long the GPU takes and thins the coat a little when a frame doesn't fit into 1/60 s:
/// an older or hot iPhone loses some hairs instead of its smooth motion.
final class DensityGovernor: @unchecked Sendable {
    /// Frames are 16.7 ms apart; above this there is no room left for the rest of the system.
    static let budget = 0.0135
    static let minimum = 0.4

    private let lock = NSLock()
    private var average = 0.0
    private var count = 0
    private var share = 1.0

    /// Part of the hairs to draw, 0.4...1.
    var fraction: Double { lock.withLock { share } }

    func reset() {
        lock.withLock {
            average = 0
            count = 0
            share = 1
        }
    }

    /// Any thread.
    func record(gpuTime: Double) {
        guard gpuTime > 0 else { return }
        lock.withLock {
            count += 1
            average += (gpuTime - average) / Double(min(count, 30))
            // Decide once per half second. Hairs don't come back until the coat changes: a coat that
            // keeps getting thicker and thinner would be worse than a slightly thinner one.
            guard count >= 30 else { return }
            if average > Self.budget { share = max(Self.minimum, share * max(0.7, Self.budget / average)) }
            count = 0
            average = 0
        }
    }
}
