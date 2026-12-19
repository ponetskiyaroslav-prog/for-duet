//
//  SubscriptionService.swift
//  FurSim
//
//  StoreKit 2: loads the Premium products, buys, restores and tracks the entitlement.
//  Product IDs must match the subscriptions created in App Store Connect (and Products.storekit).
//

import Foundation
import Observation
import StoreKit

enum PremiumProduct {
    static let monthly = "com.denis.fursim.premium.monthly"
    static let yearly = "com.denis.fursim.premium.yearly"
    static let all: [String] = [monthly, yearly]
}

enum PurchaseOutcome {
    case purchased, cancelled, pending
}

@MainActor
@Observable
final class SubscriptionService {
    private(set) var products: [Product] = []
    private(set) var isPremium = false
    private(set) var isLoadingProducts = false
    private(set) var loadError: String?
    /// Products the user can still get an introductory offer (free trial) for.
    private(set) var trialEligibleIDs: Set<String> = []

    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init() {
        #if DEBUG
        // `-premium YES` launch argument unlocks everything in debug builds (CI screenshots).
        if UserDefaults.standard.bool(forKey: "premium") { isPremium = true }
        #endif
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self.refreshEntitlements()
            }
        }
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    var monthly: Product? { products.first { $0.id == PremiumProduct.monthly } }
    var yearly: Product? { products.first { $0.id == PremiumProduct.yearly } }

    func loadProducts() async {
        guard products.isEmpty, !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            let loaded = try await Product.products(for: PremiumProduct.all)
            products = loaded.sorted { $0.price < $1.price }
            loadError = loaded.isEmpty ? "Subscriptions are not available right now." : nil
            var eligible = Set<String>()
            for product in loaded {
                if let sub = product.subscription, sub.introductoryOffer != nil,
                   await sub.isEligibleForIntroOffer {
                    eligible.insert(product.id)
                }
            }
            trialEligibleIDs = eligible
        } catch {
            loadError = "Couldn't reach the App Store. Check your connection and try again."
        }
    }

    func purchase(_ product: Product) async throws -> PurchaseOutcome {
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            let transaction = try Self.verified(verification)
            await transaction.finish()
            await refreshEntitlements()
            return .purchased
        case .userCancelled:
            return .cancelled
        case .pending:
            return .pending
        @unknown default:
            return .cancelled
        }
    }

    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var premium = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               PremiumProduct.all.contains(transaction.productID),
               transaction.revocationDate == nil {
                premium = true
            }
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "premium") { premium = true }
        #endif
        isPremium = premium
    }

    private static func verified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let value): return value
        case .unverified(_, let error): throw error
        }
    }
}
