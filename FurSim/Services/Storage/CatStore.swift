import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Keeps the cats as JSON and their photo coats as PNG files in Application Support.
/// Files are written on a background queue, so saving never costs the fur a frame.
final class CatStore {
    private let folder: URL
    private let file: URL
    private let defaults: UserDefaults
    private let queue = DispatchQueue(label: "fursim.cat-store", qos: .utility)
    private var lastSave = Date.distantPast

    init(folder: URL? = nil, defaults: UserDefaults = .standard) {
        let base = folder ?? (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                           appropriateFor: nil, create: true))?
            .appendingPathComponent("Cats", isDirectory: true) ?? FileManager.default.temporaryDirectory
        self.folder = base
        self.defaults = defaults
        file = base.appendingPathComponent("cats.json")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    // MARK: Cats

    /// Never empty. A cat that can't be read is skipped, the others stay; a file that can't be read
    /// at all is set aside instead of being overwritten.
    func loadCats() -> [CatProfile] {
        guard let data = try? Data(contentsOf: file) else { return [.starter()] }
        let cats = (try? JSONDecoder().decode([Readable<CatProfile>].self, from: data))?.compactMap(\.value) ?? []
        if cats.isEmpty {
            let aside = folder.appendingPathComponent("cats-unreadable.json")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: file, to: aside)
            return [.starter()]
        }
        return cats
    }

    func save(_ cats: [CatProfile]) {
        lastSave = Date()
        let file = file
        queue.async {
            guard let data = try? JSONEncoder().encode(cats) else { return }
            try? data.write(to: file, options: .atomic)
        }
    }

    /// For changes that come every second: writes at most every 10 seconds.
    func saveSoon(_ cats: [CatProfile]) {
        if Date().timeIntervalSince(lastSave) > 10 { save(cats) }
    }

    func waitUntilSaved() { queue.sync {} }

    var selectedCatID: UUID? {
        get { defaults.string(forKey: "selectedCatID").flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: "selectedCatID") }
    }

    // MARK: Photo coats

    func saveCoatImage(_ image: CGImage) -> String? {
        let name = "coat-\(UUID().uuidString).png"
        let url = folder.appendingPathComponent(name) as CFURL
        guard let destination = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? name : nil
    }

    func loadCoatImage(named name: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(folder.appendingPathComponent(name) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    func deleteCoatImage(named name: String) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }

    private struct Readable<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }
}
