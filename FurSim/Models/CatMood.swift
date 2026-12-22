import Foundation

/// How the cat feels about the last strokes. Pure logic, no UI and no clock of its own.
struct CatMood: Equatable {
    struct Stroke {
        var isTouching = false
        /// cm/s
        var speed: Float = 0
        /// -1 against the fur ... 1 along the fur.
        var alongGrain: Float = 0
        /// The finger is on the cat's favorite spot.
        var onFavoriteSpot = false
    }

    /// 0...1
    private(set) var purr: Float = 0
    private var delight: Float = 0

    /// Along the fur the purr grows, against it the cat goes quiet, and without petting it fades slowly.
    /// Returns true when the cat is delighted: every second of stroking its favorite spot.
    mutating func update(_ stroke: Stroke, tool: FurTool, dt: Float) -> Bool {
        guard stroke.isTouching, stroke.speed > 1.5 else {
            purr = max(0, purr - dt * (stroke.isTouching ? 0.04 : 0.12))
            return false
        }
        if stroke.alongGrain > 0.2 {
            let gain: Float = (tool == .hand ? 0.45 : 0.3) * (stroke.onFavoriteSpot ? 2 : 1)
            purr = min(1, purr + dt * gain)
            if stroke.onFavoriteSpot {
                delight += dt
                if delight >= 1 {
                    delight = 0
                    return true
                }
            }
        } else if stroke.alongGrain < -0.2 {
            purr = max(0, purr - dt * 0.9)
            delight = 0
        }
        return false
    }
}
