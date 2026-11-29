import Foundation
import Observation
import StoreKit

/// StoreKit 2 wrapper for the single non-consumable "Full Game" unlock.
@MainActor
@Observable
final class StoreManager {
    /// Must match the product ID created in App Store Connect (and Configuration.storekit).
    static let fullGameID = "com.sunilgohel.shadowarchitect.fullgame"

    private(set) var product: Product?
    private(set) var isPurchased = false
    private(set) var isBusy = false
    private(set) var loadFailed = false
    private(set) var isLoading = false
    var message: String?

    @ObservationIgnored private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
        Task { await load() }
    }

    /// Loads the product, retrying twice (after 2 s and 4 s) before reporting failure.
    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        for attempt in 0..<3 {
            do {
                product = try await Product.products(for: [Self.fullGameID]).first
                #if DEBUG
                if product == nil { print("[Store] No product returned for \(Self.fullGameID). Check the StoreKit config in the scheme or App Store Connect.") }
                #endif
            } catch {
                #if DEBUG
                print("[Store] Product load failed: \(error)")
                #endif
            }
            if product != nil || attempt == 2 { break }
            try? await Task.sleep(for: .seconds(2 << attempt))
        }
        loadFailed = product == nil
        await refreshEntitlements()
    }

    /// Buys the full game, loading the product first if it is not available yet.
    func purchaseOrLoad() async {
        if product == nil { await load() }
        if product != nil {
            await purchase()
        } else {
            message = String(localized: "The App Store isn't available right now. Check your connection and try again.")
        }
    }

    func refreshEntitlements() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case let .verified(t) = result, t.productID == Self.fullGameID, t.revocationDate == nil {
                owned = true
            }
        }
        isPurchased = owned
    }

    func purchase() async {
        guard let product, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case let .success(verification):
                if case let .verified(t) = verification {
                    await t.finish()
                    isPurchased = true
                    message = String(localized: "Thank you! All levels are unlocked.")
                } else {
                    message = String(localized: "The purchase could not be verified.")
                }
            case .pending:
                message = String(localized: "Your purchase is pending approval.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = String(localized: "Purchase failed: \(error.localizedDescription)")
        }
    }

    func restore() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await AppStore.sync()
        } catch {
            message = String(localized: "Restore failed: \(error.localizedDescription)")
            return
        }
        await refreshEntitlements()
        message = isPurchased ? String(localized: "Your purchase has been restored.") : String(localized: "No previous purchase was found for this Apple Account.")
    }

    private func handle(_ result: VerificationResult<Transaction>) async {
        if case let .verified(t) = result {
            await t.finish()
        }
        await refreshEntitlements()
    }
}
