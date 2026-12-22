import CoreGraphics
import Foundation

/// Pictures of coats: for the fur on screen and for the little round avatars.
@MainActor
final class CoatGallery {
    private let library: CatLibrary
    private let painter: CoatPainter?

    init(library: CatLibrary, painter: CoatPainter?) {
        self.library = library
        self.painter = painter
    }

    func picture(of coat: CoatSource) -> CoatPicture {
        switch coat {
        case .preset(let preset): return .preset(preset)
        case .photo(let name): return library.coatImage(named: name).map(CoatPicture.image) ?? .preset(.ginger)
        }
    }

    func swatch(of coat: CoatSource) -> CGImage? {
        switch coat {
        case .preset(let preset): return painter?.swatch(of: preset)
        case .photo(let name): return library.coatImage(named: name)
        }
    }
}
