import Foundation
import Observation
import StoreKit

/// Must match the subscriptions in App Store Connect and in Config/Products.storekit.
enum PremiumProduct {
    static let monthly = "com.denis.fursim.premium.monthly"
    static let yearly = "com.denis.fursim.premium.yearly"
    static let all = [yearly, monthly]
}

enum PurchaseOutcome {
    case purchased, cancelled, pending
}

/// Premium through StoreKit 2: products, purchase, restore and whether it is active.
@MainActor
@Observable
final class SubscriptionService {
    private(set) var products: [Product] = []
    private(set) var isPremium: Bool
    private(set) var isLoading = false
    private(set) var couldNotLoad = false
    /// Products with a free trial this user can still get.
    private(set) var trialIDs: Set<String> = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var updates: Task<Void, Never>?
    private static let cacheKey = "premium.lastKnown"
    private static let testerKey = "premium.tester"

    /// Premium without a purchase, only in builds for testers.
    private var isUnlockedForTesting: Bool {
        LaunchOptions.flag("premium") || (BuildFlavor.isInternalTest && defaults.bool(forKey: Self.testerKey))
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // What StoreKit said last time, so a subscriber never sees locks while it answers.
        isPremium = defaults.bool(forKey: Self.cacheKey) || LaunchOptions.flag("premium")
            || (BuildFlavor.isInternalTest && defaults.bool(forKey: Self.testerKey))
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refreshEntitlement()
            }
        }
    }

    deinit { updates?.cancel() }

    /// Call when the app comes to the screen: a subscription may have ended or been bought elsewhere.
    func refresh() async {
        await refreshEntitlement()
        await loadProducts()
    }

    func loadProducts() async {
        guard products.isEmpty, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let loaded = (try? await Product.products(for: PremiumProduct.all)) ?? []
        await refreshTrials(loaded)
        products = loaded.sorted { $0.price > $1.price }
        couldNotLoad = loaded.isEmpty
    }

    func purchase(_ product: Product) async throws -> PurchaseOutcome {
        switch try await product.purchase() {
        case .success(let result):
            guard case .verified(let transaction) = result else { throw StoreKitError.notEntitled }
            await transaction.finish()
            await refreshEntitlement()
            await refreshTrials(products)
            return .purchased
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    /// Asks the App Store for purchases made on other devices. The system may ask for the password.
    func restore() async throws {
        try await AppStore.sync()
        await refreshEntitlement()
    }

    func unlockForTesting() {
        guard BuildFlavor.isInternalTest else { return }
        defaults.set(true, forKey: Self.testerKey)
        isPremium = true
    }

    func refreshEntitlement() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, PremiumProduct.all.contains(transaction.productID),
               transaction.revocationDate == nil {
                active = true
            }
        }
        defaults.set(active, forKey: Self.cacheKey)
        let premium = active || isUnlockedForTesting
        if premium != isPremium { isPremium = premium }
    }

    private func refreshTrials(_ products: [Product]) async {
        var ids = Set<String>()
        for product in products {
            if let subscription = product.subscription, subscription.introductoryOffer?.paymentMode == .freeTrial,
               await subscription.isEligibleForIntroOffer {
                ids.insert(product.id)
            }
        }
        trialIDs = ids
    }
}
