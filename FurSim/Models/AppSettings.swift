import Foundation

struct AppSettings: Codable, Equatable {
    var purrVolume = 0.8
    var strokeSounds = true
    var haptics = true
    /// Sound also plays when the ring switch is on silent.
    var playInSilentMode = true
    var quality = FurQuality.balanced
    var furLength = 1.0
    var tiltGravity = true
    var breathing = true
    var hideControlsWhilePetting = true

    init() {}

    /// A setting missing from the saved file keeps its default, so new settings don't reset the old ones.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, into value: inout T) {
            if let saved = try? c.decodeIfPresent(T.self, forKey: key) { value = saved }
        }
        read(.purrVolume, into: &purrVolume)
        read(.strokeSounds, into: &strokeSounds)
        read(.haptics, into: &haptics)
        read(.playInSilentMode, into: &playInSilentMode)
        read(.quality, into: &quality)
        read(.furLength, into: &furLength)
        read(.tiltGravity, into: &tiltGravity)
        read(.breathing, into: &breathing)
        read(.hideControlsWhilePetting, into: &hideControlsWhilePetting)
    }
}
