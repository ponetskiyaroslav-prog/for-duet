import StoreKit
import StoreKitTest
import XCTest
@testable import FurSim

@MainActor
final class StoreTests: XCTestCase {
    private var session: SKTestSession!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        // From the test bundle: Xcode Cloud runs tests on a machine that has no source code.
        let config = try XCTUnwrap(Bundle(for: StoreTests.self).url(forResource: "Products", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: config)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defaults = UserDefaults(suiteName: UUID().uuidString)
    }

    override func tearDown() async throws { session.clearTransactions() }

    private func loaded() async throws -> SubscriptionService {
        let store = SubscriptionService(defaults: defaults)
        await store.refresh()
        try XCTSkipIf(store.products.isEmpty, "StoreKit testing isn't available on this machine")
        return store
    }

    func testPlans() async throws {
        let store = try await loaded()
        XCTAssertFalse(store.isPremium)
        let paywall = PaywallViewModel(reason: .welcome, subscriptions: store, router: AppRouter())
        XCTAssertEqual(paywall.plans.map(\.title), ["Yearly", "Monthly"])
        XCTAssertEqual(paywall.plans[0].price, "$29.99 per year")
        XCTAssertEqual(paywall.plans[0].trial, "7 days")
        XCTAssertEqual(paywall.plans[1].trial, "3 days")
        XCTAssertEqual(paywall.plans[0].badge, "Save 49%")
        XCTAssertTrue(paywall.terms.contains("Free for 7 days, then $29.99 per year"))
    }

    /// Someone picks a photo coat, subscribes, and the cat they were making is saved.
    func testSubscribingFinishesWhatTheUserWasDoing() async throws {
        let store = try await loaded()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = CatLibrary(store: CatStore(folder: folder, defaults: defaults))
        let router = AppRouter()
        let gallery = CoatGallery(library: library, painter: nil)
        router.openEditor(.newCat)
        let editor = CatEditorViewModel(target: .newCat, library: library, gallery: gallery, subscriptions: store, router: router)
        editor.name = "Luna"
        editor.choose(.calico)
        XCTAssertTrue(editor.needsUnlock)
        editor.save()
        XCTAssertEqual(router.paywall, .premiumCoat)
        XCTAssertNotNil(router.editor)
        XCTAssertEqual(library.cats.count, 1)

        let paywall = PaywallViewModel(reason: .premiumCoat, subscriptions: store, router: router)
        await paywall.buy()
        XCTAssertTrue(store.isPremium)
        XCTAssertNil(router.paywall)
        XCTAssertNil(router.editor)
        XCTAssertEqual(library.selected.name, "Luna")
        XCTAssertEqual(library.selected.coat, .preset(.calico))
        XCTAssertNil(library.tryOn)
    }

    func testClosingThePaywallKeepsTheDraft() async throws {
        let store = SubscriptionService(defaults: defaults)
        let router = AppRouter()
        var saved = false
        router.openEditor(.newCat)
        router.presentPaywall(.photoCoat) { saved = true }
        router.closePaywall(unlocked: false)
        XCTAssertFalse(saved)
        XCTAssertEqual(router.editor, .newCat)
        XCTAssertFalse(store.isPremium)
    }
}
