import simd

/// The way a hand moves over the fur by itself: behind the paywall, in the first lesson and in CI videos.
/// Points are on the skin: x across the back, z from the head (negative) to the tail.
struct StrokePath: Equatable {
    struct Segment {
        let duration: Float
        /// Nil while the hand is lifted. The argument runs from 0 to 1.
        let point: ((Float) -> SIMD2<Float>)?
    }

    let name: String
    let segments: [Segment]
    var period: Float { segments.reduce(0) { $0 + $1.duration } }

    static func == (a: StrokePath, b: StrokePath) -> Bool { a.name == b.name }

    /// Which segment is on at `time`, and where the hand is (nil when lifted).
    func sample(at time: Float) -> (segment: Int, point: SIMD2<Float>?) {
        var t = time.truncatingRemainder(dividingBy: period)
        for (i, segment) in segments.enumerated() {
            if t < segment.duration || i == segments.count - 1 {
                return (i, segment.point.map { $0(min(max(t / segment.duration, 0), 1)) })
            }
            t -= segment.duration
        }
        return (0, nil)
    }

    // MARK: Paths of the app

    /// Shows a newcomer what to do: slow strokes from head to tail.
    static let lesson = StrokePath(name: "lesson", segments: [
        pause(0.8),
        stroke(2.6, from: [0.4, -7], to: [0.2, 1], sway: 0.5),
        pause(1.6)
    ])

    /// Lazy strokes in the upper third of the screen, above the paywall.
    static let above = StrokePath(name: "above", segments: [
        pause(0.5),
        stroke(2.8, from: [-2.2, -9], to: [-1.2, -1.5], sway: 0.4),
        pause(0.7),
        stroke(2.8, from: [1.8, -9], to: [1.4, -1.5], sway: 0.4),
        pause(1.2)
    ])

    // MARK: Paths for CI

    static func named(_ name: String) -> StrokePath {
        switch name {
        case "grain":      // along the fur, against it, then smoothed back down
            return StrokePath(name: name, segments: [
                stroke(2.6, from: [0.3, -5], to: [0.3, 4], sway: 0.5), pause(0.6),
                stroke(2.4, from: [-0.3, 4], to: [-0.3, -5]), pause(0.9),
                stroke(3.4, from: [0, -5.5], to: [0, 4.5], sway: 0.4), pause(1.2)
            ])
        case "play":       // fast, slow, circles, zigzag
            return StrokePath(name: name, segments: [
                stroke(0.8, from: [-2, -8], to: [-2, 6]), pause(0.35),
                stroke(3.0, from: [1.6, -8], to: [1.6, 6]), pause(0.4),
                Segment(duration: 3.2) { u in
                    let a = u * .pi * 3
                    return SIMD2(2.6 * sinf(a), -1 - 2.6 * cosf(a))
                },
                pause(0.35),
                Segment(duration: 2.6) { u in
                    let triangle = 2 * abs(2 * (u * 3 - floorf(u * 3 + 0.5)))
                    return SIMD2(2.6 * (triangle - 1), -8 + 14 * u)
                },
                pause(1.2)
            ])
        case "brush":      // three long passes side by side
            return StrokePath(name: name, segments: [
                stroke(2, from: [-2.4, -9], to: [-2.4, 7]), pause(0.35),
                stroke(2, from: [0, -9], to: [0, 7]), pause(0.35),
                stroke(2, from: [2.4, -9], to: [2.4, 7]), pause(1.3)
            ])
        default:           // one long stroke down the back in a gentle S
            return StrokePath(name: "s", segments: [
                Segment(duration: 3) { u in SIMD2(1.8 * sinf(u * 4), -9 + 15 * u) }, pause(1)
            ])
        }
    }

    private static func pause(_ duration: Float) -> Segment { Segment(duration: duration, point: nil) }

    private static func stroke(_ duration: Float, from a: SIMD2<Float>, to b: SIMD2<Float>, sway: Float = 0) -> Segment {
        Segment(duration: duration) { u in
            let e = u * u * (3 - 2 * u)
            var p = a + (b - a) * e
            p.x += sway * sinf(e * .pi * 2)
            return p
        }
    }
}
