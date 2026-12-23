import Foundation
import Observation
import StoreKit

@MainActor
@Observable
final class PaywallViewModel {
    struct Plan: Identifiable, Equatable {
        let id: String
        let title: String
        /// "$29.99 per year"
        let price: String
        /// "$2.50 a month"
        let detail: String?
        let badge: String?
        /// "7 days", when a free trial is available.
        let trial: String?
    }

    struct Benefit: Identifiable {
        let symbol: String
        let text: String
        var id: String { text }
    }

    let reason: PaywallReason
    var selectedID = PremiumProduct.yearly
    var message: String?
    private(set) var isWorking = false

    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let router: AppRouter

    init(reason: PaywallReason, subscriptions: SubscriptionService, router: AppRouter) {
        self.reason = reason
        self.subscriptions = subscriptions
        self.router = router
    }

    // MARK: For the view

    /// What they came for is first.
    var benefits: [Benefit] {
        let all: [(PaywallReason, Benefit)] = [
            (.photoCoat, Benefit(symbol: "camera.fill", text: "Your own cat's fur, from a photo")),
            (.brush, Benefit(symbol: "comb.fill", text: "The brush, with its crisp quiet sound")),
            (.nap, Benefit(symbol: "moon.fill", text: "Nap mode: purring that fades as you drift off")),
            (.premiumCoat, Benefit(symbol: "pawprint.fill", text: "All 8 coats, thicker fur and up to 12 cats"))
        ]
        let first = reason == .moreCats || reason == .density ? .premiumCoat : reason
        return (all.filter { $0.0 == first } + all.filter { $0.0 != first }).map(\.1)
    }

    var plans: [Plan] {
        let plans = subscriptions.products.map(plan)
        return plans.isEmpty && LaunchOptions.flag("demoPrices") ? Self.samplePlans : plans
    }

    var selected: Plan? { plans.first { $0.id == selectedID } ?? plans.first }
    var isLoading: Bool { plans.isEmpty && !subscriptions.couldNotLoad }

    var buttonTitle: String { selected?.trial == nil ? "Subscribe" : "Start free trial" }

    /// Price, period and renewal next to the button, as the App Store asks.
    var terms: String {
        guard let plan = selected else { return "" }
        let price = plan.trial.map { "Free for \($0), then \(plan.price)." } ?? "\(plan.price)."
        return price + " Renews automatically until you cancel in your App Store account, at least 24 hours before the period ends."
    }

    // MARK: Intents

    func load() async { await subscriptions.loadProducts() }

    func buy() async {
        guard let id = selected?.id, let product = subscriptions.products.first(where: { $0.id == id }), !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            switch try await subscriptions.purchase(product) {
            case .purchased: router.closePaywall(unlocked: true)
            case .pending: message = "Your purchase is waiting for approval. Premium turns on by itself once it's approved."
            case .cancelled: break
            }
        } catch {
            message = "The purchase didn't go through, and you weren't charged. Please try again."
        }
    }

    func restore() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await subscriptions.restore()
            if subscriptions.isPremium {
                router.closePaywall(unlocked: true)
            } else {
                message = "There is no active subscription on this Apple Account."
            }
        } catch StoreKitError.userCancelled {
        } catch {
            message = "The App Store didn't answer. Please try again in a moment."
        }
    }

    /// Only in builds for testers, see `BuildFlavor`.
    var canUnlockForTesting: Bool { BuildFlavor.isInternalTest }

    func unlockForTesting() {
        subscriptions.unlockForTesting()
        if subscriptions.isPremium { router.closePaywall(unlocked: true) }
    }

    func close() { router.closePaywall(unlocked: false) }

    // MARK: Plans

    private func plan(_ product: Product) -> Plan {
        let isYearly = product.id == PremiumProduct.yearly
        var trial: String?
        if subscriptions.trialIDs.contains(product.id), let offer = product.subscription?.introductoryOffer {
            trial = Self.describe(offer.period.unit, offer.period.value * offer.periodCount)
        }
        let monthly = subscriptions.products.first { $0.id == PremiumProduct.monthly }
        return Plan(id: product.id,
                    title: isYearly ? "Yearly" : "Monthly",
                    price: "\(product.displayPrice) per \(isYearly ? "year" : "month")",
                    detail: isYearly ? "\((product.price / 12).formatted(product.priceFormatStyle)) a month" : nil,
                    badge: isYearly ? monthly.flatMap { Self.saving(yearly: product.price, monthly: $0.price) } : nil,
                    trial: trial)
    }

    static func saving(yearly: Decimal, monthly: Decimal) -> String? {
        guard monthly > 0 else { return nil }
        let percent = NSDecimalNumber(decimal: (monthly * 12 - yearly) / (monthly * 12) * 100).intValue
        return percent >= 5 ? "Save \(percent)%" : nil
    }

    static func describe(_ unit: Product.SubscriptionPeriod.Unit, _ value: Int) -> String {
        func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        switch unit {
        case .day: return count(value, "day")
        case .week: return count(value * 7, "day")
        case .month: return count(value, "month")
        case .year: return count(value, "year")
        @unknown default: return count(value, "day")
        }
    }

    private static let samplePlans = [
        Plan(id: PremiumProduct.yearly, title: "Yearly", price: "$29.99 per year", detail: "$2.50 a month", badge: "Save 49%", trial: "7 days"),
        Plan(id: PremiumProduct.monthly, title: "Monthly", price: "$4.99 per month", detail: nil, badge: nil, trial: "3 days")
    ]
}
