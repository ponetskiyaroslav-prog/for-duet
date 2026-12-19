//
//  CatStore.swift
//  FurSim
//
//  Saves cats as JSON and their photo coats as PNG files in Application Support.
//

import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

final class CatStore {
    private let directory: URL
    private let catsFile: URL
    private let selectedKey = "selectedCatID"
    private let defaults: UserDefaults

    init(fileManager: FileManager = .default, defaults: UserDefaults = .standard) {
        let base = (try? fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                         appropriateFor: nil, create: true))
            ?? fileManager.temporaryDirectory
        directory = base.appendingPathComponent("Cats", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        catsFile = directory.appendingPathComponent("cats.json")
        self.defaults = defaults
    }

    func loadCats() -> [CatProfile] {
        guard let data = try? Data(contentsOf: catsFile),
              let cats = try? JSONDecoder().decode([CatProfile].self, from: data),
              !cats.isEmpty else {
            return [CatProfile.starter]
        }
        return cats
    }

    func saveCats(_ cats: [CatProfile]) {
        guard let data = try? JSONEncoder().encode(cats) else { return }
        try? data.write(to: catsFile, options: .atomic)
    }

    var selectedCatID: UUID? {
        get { defaults.string(forKey: selectedKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: selectedKey) }
    }

    // MARK: Coat images

    func saveCoatImage(_ image: CGImage) -> String? {
        let name = "coat-\(UUID().uuidString).png"
        let url = directory.appendingPathComponent(name)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? name : nil
    }

    func loadCoatImage(named name: String) -> CGImage? {
        let url = directory.appendingPathComponent(name)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    func deleteCoatImage(named name: String) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }
}
