//
//  PaywallViewModel.swift
//  FurSim
//

import Foundation
import Observation
import StoreKit

@MainActor
@Observable
final class PaywallViewModel {
    struct Plan: Identifiable, Equatable {
        let id: String
        let title: String
        let price: String
        let detail: String
        let badge: String?
        let hasTrial: Bool
    }

    let reason: PaywallReason
    var selectedPlanID: String = PremiumProduct.yearly
    private(set) var isPurchasing = false
    var errorMessage: String?

    @ObservationIgnored private let subscriptions: SubscriptionService
    @ObservationIgnored private let router: AppRouter

    init(reason: PaywallReason, subscriptions: SubscriptionService, router: AppRouter) {
        self.reason = reason
        self.subscriptions = subscriptions
        self.router = router
    }

    struct Benefit: Identifiable {
        let icon: String
        let text: String
        var id: String { text }
    }

    static let benefits: [Benefit] = [
        Benefit(icon: "camera.fill", text: "Grow your own cat's fur from a photo"),
        Benefit(icon: "paintbrush.pointed.fill", text: "Slow, satisfying brushing with ASMR sound"),
        Benefit(icon: "pawprint.fill", text: "All coats and up to 12 cats"),
        Benefit(icon: "sparkles", text: "Densest, most realistic fur")
    ]

    var isLoading: Bool { subscriptions.isLoadingProducts && subscriptions.products.isEmpty && !Self.demoPrices }
    var loadError: String? { subscriptions.products.isEmpty && !Self.demoPrices ? subscriptions.loadError : nil }

    /// `-demoPrices YES` (debug builds): show sample plans when the App Store isn't reachable (CI screenshots).
    private static var demoPrices: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "demoPrices")
        #else
        return false
        #endif
    }
    var isPremium: Bool { subscriptions.isPremium }

    var plans: [Plan] {
        var result: [Plan] = []
        if let yearly = subscriptions.yearly {
            let monthlyEquivalent = (yearly.price / 12).formatted(yearly.priceFormatStyle)
            result.append(Plan(id: yearly.id, title: "Yearly", price: yearly.displayPrice,
                               detail: "\(monthlyEquivalent) / month, billed yearly",
                               badge: savingsBadge(yearly: yearly),
                               hasTrial: subscriptions.trialEligibleIDs.contains(yearly.id)))
        }
        if let monthly = subscriptions.monthly {
            result.append(Plan(id: monthly.id, title: "Monthly", price: monthly.displayPrice,
                               detail: "Billed monthly", badge: nil,
                               hasTrial: subscriptions.trialEligibleIDs.contains(monthly.id)))
        }
        if result.isEmpty && Self.demoPrices {
            result = [
                Plan(id: PremiumProduct.yearly, title: "Yearly", price: "$29.99",
                     detail: "$2.50 / month, billed yearly", badge: "Save 50%", hasTrial: true),
                Plan(id: PremiumProduct.monthly, title: "Monthly", price: "$4.99",
                     detail: "Billed monthly", badge: nil, hasTrial: false)
            ]
        }
        return result
    }

    private func savingsBadge(yearly: Product) -> String? {
        guard let monthly = subscriptions.monthly, monthly.price > 0 else { return nil }
        let full = monthly.price * 12
        let saving = (full - yearly.price) / full
        let percent = NSDecimalNumber(decimal: saving * 100).intValue
        return percent >= 5 ? "Save \(percent)%" : nil
    }

    var selectedPlan: Plan? { plans.first { $0.id == selectedPlanID } ?? plans.first }

    var ctaTitle: String {
        guard let plan = selectedPlan else { return "Continue" }
        return plan.hasTrial ? "Try free, then \(plan.price)" : "Subscribe for \(plan.price)"
    }

    /// Apple requires the price, period and renewal terms next to the button.
    var legalText: String {
        guard let plan = selectedPlan, let product = subscriptions.products.first(where: { $0.id == plan.id }) else {
            return "Subscriptions renew automatically until canceled."
        }
        let period = product.subscription?.subscriptionPeriod.unit == .year ? "year" : "month"
        var text = ""
        if plan.hasTrial, let offer = product.subscription?.introductoryOffer {
            text = "Free for \(Self.describe(offer.period)), then \(plan.price) per \(period). "
        } else {
            text = "\(plan.price) per \(period). "
        }
        return text + "Renews automatically until canceled. Cancel anytime in Settings at least 24 hours before renewal."
    }

    private static func describe(_ period: Product.SubscriptionPeriod) -> String {
        let unit: String
        switch period.unit {
        case .day: unit = period.value == 1 ? "day" : "days"
        case .week: unit = period.value == 1 ? "week" : "weeks"
        case .month: unit = period.value == 1 ? "month" : "months"
        case .year: unit = period.value == 1 ? "year" : "years"
        @unknown default: unit = "days"
        }
        return "\(period.value) \(unit)"
    }

    // MARK: Intents

    func onAppear() async {
        await subscriptions.loadProducts()
        if !plans.contains(where: { $0.id == selectedPlanID }), let first = plans.first {
            selectedPlanID = first.id
        }
    }

    func purchase() async {
        guard let plan = selectedPlan,
              let product = subscriptions.products.first(where: { $0.id == plan.id }) else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            let outcome = try await subscriptions.purchase(product)
            switch outcome {
            case .purchased: router.dismiss()
            case .pending: errorMessage = "Your purchase is waiting for approval. Premium unlocks as soon as it's approved."
            case .cancelled: break
            }
        } catch {
            errorMessage = "The purchase didn't go through. Please try again."
        }
    }

    func restore() async {
        isPurchasing = true
        defer { isPurchasing = false }
        await subscriptions.restore()
        if subscriptions.isPremium {
            router.dismiss()
        } else {
            errorMessage = "We didn't find an active subscription for this Apple ID."
        }
    }

    func close() {
        router.dismiss()
    }
}
