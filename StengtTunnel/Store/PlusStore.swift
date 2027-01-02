//
//  PlusStore.swift
//  Stengt tunnel
//
//  Stengt tunnel+: the subscription bought in the App Store (StoreKit 2).
//

import Foundation
import StoreKit

@MainActor
final class PlusStore: ObservableObject {
    static let shared = PlusStore()

    static let productID = "stplus"
    private static let cacheKey = "subscriptionActive"

    /// True while the subscription runs. Starts from what was known at the last launch.
    @Published private(set) var isActive: Bool {
        didSet {
            UserDefaults.standard.set(isActive, forKey: Self.cacheKey)
        }
    }
    /// True once the App Store has been asked in this session.
    @Published private(set) var hasValidated = false
    @Published private(set) var product: Product?
    @Published private(set) var isPurchasing = false
    @Published var errorMessage: String?

    private var updates: Task<Void, Never>?

    private init() {
        isActive = UserDefaults.standard.bool(forKey: Self.cacheKey)
        // Renewals, refunds and purchases made on other devices.
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                }
                await self?.refreshEntitlement()
            }
        }
        Task {
            await refreshEntitlement()
            await loadProduct()
        }
    }

    /// Asks the App Store whether the subscription runs.
    func refreshEntitlement() async {
        var active = false
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement else { continue }
            if transaction.productID == Self.productID && transaction.revocationDate == nil {
                active = true
            }
        }
        if DebugLaunch.plus {
            active = true
        }
        isActive = active
        hasValidated = true
    }

    func loadProduct() async {
        guard product == nil else { return }
        do {
            product = try await Product.products(for: [Self.productID]).first
        } catch {
            print("Could not fetch the product: \(error.localizedDescription)")
        }
    }

    func purchase() async {
        guard let product, !isPurchasing else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                }
                await refreshEntitlement()
            case .userCancelled, .pending:
                break
            @unknown default:
                break
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restore() async {
        do {
            try await AppStore.sync()
        } catch {
            // The user cancelled the sign-in, or there is no network.
            print("Could not restore: \(error.localizedDescription)")
        }
        await refreshEntitlement()
    }

    /// "49,00 kr every 3 months"
    var priceText: String? {
        guard let product else { return nil }
        guard let period = product.subscription?.subscriptionPeriod else { return product.displayPrice }
        let unit: String
        switch period.unit {
        case .day: unit = NSLocalizedString("day", comment: "Subscription period")
        case .week: unit = NSLocalizedString("week", comment: "Subscription period")
        case .month: unit = NSLocalizedString("month", comment: "Subscription period")
        case .year: unit = NSLocalizedString("year", comment: "Subscription period")
        @unknown default: unit = ""
        }
        let every = period.value > 1 ? "\(period.value). \(unit)" : unit
        return String(format: NSLocalizedString("Subscribe for %@ every %@", comment: "Price and period"), product.displayPrice, every)
    }
}
