import ShadowCore
import StoreKit
import SwiftUI

struct StoreView: View {
    @Environment(StoreManager.self) private var store
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    LogoMark().frame(width: 96, height: 96).accessibilityHidden(true)
                    Text("Shadow Architect\nFull Game")
                        .font(Theme.display(30, relativeTo: .title))
                        .multilineTextAlignment(.center)

                    VStack(alignment: .leading, spacing: 14) {
                        Feature(icon: "square.grid.3x3.fill",
                                text: "Unlock all \(app.levels.count) levels (\(app.levels.count - UnlockPolicy.freeLevelCount) more puzzles)")
                        Feature(icon: "sun.max.fill", text: "World 3 · Dusk: puzzles where you move the sun")
                        Feature(icon: "square.split.2x1.fill", text: "World 4 · Twin Suns: two walls, two shadows")
                        Feature(icon: "infinity", text: "Endless mode: unlimited new puzzles")
                        Feature(icon: "checkmark.seal.fill", text: "One-time purchase. No ads, no subscription.")
                    }
                    .frame(maxWidth: 420, alignment: .leading)

                    if store.isPurchased {
                        Label("Full game unlocked", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(Color(uiColor: Theme.targetMatched))
                    } else {
                        VStack(spacing: 8) {
                            Button {
                                Task { await store.purchaseOrLoad() }
                            } label: {
                                if store.isBusy || store.isLoading {
                                    ProgressView().tint(.white)
                                } else if let product = store.product {
                                    Text("Unlock for \(product.displayPrice)")
                                } else {
                                    Text("Unlock Full Game")
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(store.isBusy || store.isLoading)

                            if store.loadFailed && !store.isLoading {
                                Text("Price unavailable — check your connection. Tap Unlock to try again.")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                                    .multilineTextAlignment(.center)
                            }
                        }
                    }

                    Button("Restore Purchases") {
                        Task { await store.restore() }
                    }
                    .disabled(store.isBusy)

                    Text("Payment is charged to your Apple Account. The purchase is tied to your Apple Account and can be restored on your other devices. Family Sharing is supported.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.paper.ignoresSafeArea())
            .task { if store.product == nil { await store.load() } }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Store", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
                Button("OK") { store.message = nil }
            } message: {
                Text(store.message ?? "")
            }
        }
    }
}

private struct Feature: View {
    let icon: String
    let text: LocalizedStringKey
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .frame(width: iconWidth)
            Text(text)
                .font(.system(.body, design: .rounded))
        }
    }
}
