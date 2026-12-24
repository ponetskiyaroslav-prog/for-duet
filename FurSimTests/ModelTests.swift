import XCTest
@testable import FurSim

final class CatMoodTests: XCTestCase {
    private func stroke(_ mood: inout CatMood, seconds: Float, along: Float, speed: Float = 8, spot: Bool = false) -> Int {
        var delights = 0
        for _ in 0..<Int(seconds * 60) {
            let s = CatMood.Stroke(isTouching: true, speed: speed, alongGrain: along, onFavoriteSpot: spot)
            if mood.update(s, tool: .hand, dt: 1 / 60) { delights += 1 }
        }
        return delights
    }

    func testStrokingAlongTheFurMakesItPurr() {
        var mood = CatMood()
        _ = stroke(&mood, seconds: 1, along: 1)
        XCTAssertEqual(mood.purr, 0.45, accuracy: 0.02)
    }

    func testStrokingAgainstTheFurStopsIt() {
        var mood = CatMood()
        _ = stroke(&mood, seconds: 3, along: 1)
        _ = stroke(&mood, seconds: 1.5, along: -1)
        XCTAssertEqual(mood.purr, 0)
    }

    func testPurrFadesSlowlyWithoutPetting() {
        var mood = CatMood()
        _ = stroke(&mood, seconds: 3, along: 1)
        for _ in 0..<60 { _ = mood.update(CatMood.Stroke(), tool: .hand, dt: 1 / 60) }
        XCTAssertEqual(mood.purr, 0.88, accuracy: 0.02)
    }

    func testFavoriteSpotDelightsEverySecondAndPurrsTwiceAsFast() {
        var mood = CatMood()
        XCTAssertEqual(stroke(&mood, seconds: 2.1, along: 1, spot: true), 2)
        XCTAssertEqual(mood.purr, 1)
    }
}

final class CatProfileTests: XCTestCase {
    func testBondLevels() {
        var cat = CatProfile.starter()
        XCTAssertEqual(cat.bondLevel, 1)
        for level in 2...CatProfile.maxBondLevel {
            cat.bondSeconds = CatProfile.seconds(forLevel: level) - 1
            XCTAssertEqual(cat.bondLevel, level - 1)
            cat.bondSeconds += 1.5
            XCTAssertEqual(cat.bondLevel, level)
            XCTAssertLessThan(cat.bondProgress, level == CatProfile.maxBondLevel ? 1.1 : 0.1)
        }
        cat.bondSeconds = 1_000_000
        XCTAssertEqual(cat.bondLevel, CatProfile.maxBondLevel)
        XCTAssertEqual(cat.bondProgress, 1)
    }

    func testNames() {
        XCTAssertNil(CatProfile.cleanName("  \n"))
        XCTAssertEqual(CatProfile.cleanName(" Luna "), "Luna")
        XCTAssertEqual(CatProfile.cleanName(String(repeating: "a", count: 80))?.count, CatProfile.maxNameLength)
    }

    func testFavoriteSpotIsOnScreenAndNeverMoves() {
        for _ in 0..<200 {
            let cat = CatProfile.starter()
            XCTAssertEqual(cat.favoriteSpot, cat.favoriteSpot)
            XCTAssertTrue(abs(cat.favoriteSpot.x) <= 2.41)
            XCTAssertTrue((-5.6...2.6).contains(cat.favoriteSpot.y))
        }
    }

    func testDaysTogetherCountTheFirstDay() {
        let now = Date()
        XCTAssertEqual(CatProfile(name: "A", coat: .preset(.ginger), createdAt: now).daysTogether(now: now), 1)
        XCTAssertEqual(CatProfile(name: "A", coat: .preset(.ginger), createdAt: now - 86_400 * 3).daysTogether(now: now), 4)
    }
}

final class StorageTests: XCTestCase {
    private var folder: URL!
    private var defaults: UserDefaults!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defaults = UserDefaults(suiteName: folder.lastPathComponent)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testCatsSurviveARestart() {
        let store = CatStore(folder: folder, defaults: defaults)
        let cats = [CatProfile(name: "Luna", coat: .preset(.calico), bondSeconds: 90, favoriteSpotFound: true),
                    CatProfile(name: "Tom", coat: .photo(fileName: "x.png"))]
        store.save(cats)
        store.waitUntilSaved()
        let loaded = CatStore(folder: folder, defaults: defaults).loadCats()
        XCTAssertEqual(loaded.map(\.id), cats.map(\.id))
        XCTAssertEqual(loaded.map(\.coat), cats.map(\.coat))
        XCTAssertEqual(loaded[0].bondSeconds, 90)
        XCTAssertTrue(loaded[0].favoriteSpotFound)
    }

    /// The exact format of the previous version of the app.
    func testReadsCatsOfThePreviousVersion() throws {
        let store = CatStore(folder: folder, defaults: defaults)
        let json = #"[{"id":"7D8F0A5E-7A3B-4B57-9A53-0C6C1C5B1F11","name":"Mochi","coat":{"preset":{"_0":"ginger"}},"bondSeconds":300,"createdAt":787000000},{"id":"7D8F0A5E-7A3B-4B57-9A53-0C6C1C5B1F12","name":"Luna","coat":{"photo":{"fileName":"coat-1.png"}},"bondSeconds":12,"createdAt":787000000}]"#
        try Data(json.utf8).write(to: folder.appendingPathComponent("cats.json"))
        let cats = store.loadCats()
        XCTAssertEqual(cats.map(\.name), ["Mochi", "Luna"])
        XCTAssertEqual(cats[1].coat, .photo(fileName: "coat-1.png"))
    }

    func testOneBrokenCatDoesNotTakeTheOthersWithIt() throws {
        let store = CatStore(folder: folder, defaults: defaults)
        let json = #"[{"id":"nonsense"},{"id":"7D8F0A5E-7A3B-4B57-9A53-0C6C1C5B1F12","name":"Luna","coat":{"preset":{"_0":"silver"}}}]"#
        try Data(json.utf8).write(to: folder.appendingPathComponent("cats.json"))
        XCTAssertEqual(store.loadCats().map(\.name), ["Luna"])
    }

    func testAnUnreadableFileIsKeptAside() throws {
        let store = CatStore(folder: folder, defaults: defaults)
        try Data("broken".utf8).write(to: folder.appendingPathComponent("cats.json"))
        XCTAssertEqual(store.loadCats().count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("cats-unreadable.json").path))
    }

    func testOldSettingsKeepTheirValuesWhenNewOnesAppear() throws {
        let old = #"{"purrVolume":0.3,"strokeSounds":false,"haptics":true,"quality":0,"furLength":1.2,"tiltGravity":false,"breathing":true,"hideControlsWhilePetting":true}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(old.utf8))
        XCTAssertEqual(settings.purrVolume, 0.3)
        XCTAssertEqual(settings.quality, .light)
        XCTAssertFalse(settings.tiltGravity)
        XCTAssertTrue(settings.playInSilentMode)
    }

    @MainActor
    func testLibraryNeverRunsOutOfCats() {
        let library = CatLibrary(store: CatStore(folder: folder, defaults: defaults))
        let first = library.selected.id
        library.delete(first)
        XCTAssertEqual(library.cats.count, 1)
        library.add(CatProfile(name: "Luna", coat: .preset(.silver)))
        XCTAssertEqual(library.selected.name, "Luna")
        library.delete(library.selected.id)
        XCTAssertEqual(library.selected.id, first)
    }

    @MainActor
    func testPettingCountsForTheCatThatWasPetted() {
        let library = CatLibrary(store: CatStore(folder: folder, defaults: defaults))
        let first = library.selected.id
        library.addPetting(seconds: 0.5)
        library.add(CatProfile(name: "Luna", coat: .preset(.silver)))
        library.addPetting(seconds: 2)
        XCTAssertEqual(library.cat(first)?.bondSeconds, 0.5)
        XCTAssertEqual(library.selected.bondSeconds, 2)
    }
}

final class SoundTests: XCTestCase {
    private func play(_ set: (SoundTargets) -> Void, seconds: Float = 4) -> (left: [Float], right: [Float]) {
        let targets = SoundTargets()
        set(targets)
        let synth = SoundSynth(sampleRate: 48_000, targets: targets)
        let count = Int(seconds * 48_000)
        var left = [Float](repeating: 0, count: count), right = left
        synth.render(left: &left, right: &right, count: count)
        return (left, right)
    }

    private func loudness(_ x: [Float]) -> Float { (x.reduce(0) { $0 + $1 * $1 } / Float(x.count)).squareRoot() }

    func testSilentWithoutPetting() {
        XCTAssertEqual(play { _ in }.left.map(abs).max(), 0)
    }

    func testFullPurrAndBrushDontClip() {
        let sound = play { $0.purr = 1; $0.stroke = 1; $0.brightness = 1 }
        XCTAssertTrue(sound.left.allSatisfy { $0.isFinite && abs($0) < 1 })
        XCTAssertGreaterThan(loudness(sound.left), 0.06)
    }

    func testStrokesFollowTheFinger() {
        let sound = play { $0.stroke = 0.6; $0.pan = -1 }
        XCTAssertGreaterThan(loudness(sound.left), loudness(sound.right) * 2)
    }
}
