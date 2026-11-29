import ShadowCore
import SwiftUI

struct WinView: View {
    let level: Level
    let moves: Int
    let stars: Int
    /// The player's shadow in the target outline, one per wall.
    var shadows: [CGImage] = []
    let replay: () -> Void
    let watchSolution: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var shadowScaled: CGFloat = 96
    private var shadowSize: CGFloat { min(shadowScaled, 140) }
    @State private var shownStars = 0

    var body: some View {
        let next = app.next(after: level)
        VStack(spacing: 16) {
            Text("Solved!")
                .font(Theme.display(36, relativeTo: .largeTitle))
                .foregroundStyle(Theme.ink)
            if !shadows.isEmpty {
                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        ForEach(Array(shadows.enumerated()), id: \.offset) { _, image in
                            Image(decorative: image, scale: 1)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: shadowSize, height: shadowSize)
                                .clipShape(.rect(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.ink.opacity(0.1)))
                        }
                    }
                    Text("You made this")
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Your shadow matches the target")
            }
            StarsView(count: shownStars, size: 34)
                .scaleEffect(shownStars == stars ? 1 : 0.94)
                .accessibilityLabel("\(stars) of 3 stars")
            Text("\(moves) moves · par \(level.par)")
                .font(.system(.body, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.secondaryText)
            if stars < 3 {
                Text("Solve it in \(level.par) moves for three stars.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 10) {
                if level.isEndless {
                    Text("Endless puzzles solved: \(app.endlessSolved)")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                    Button {
                        app.nextEndless(after: level)
                    } label: {
                        Label("Next Puzzle", systemImage: "infinity")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    Button {
                        app.path = []
                    } label: {
                        Label("Home", systemImage: "house.fill")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                } else if level.isDaily {
                    VStack(spacing: 6) {
                        Label("\(app.dailyStreak)-day streak", systemImage: "flame.fill")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Theme.accentText)
                        Label(app.streakInfo.protectionReady
                              ? String(localized: "Miss a day? Your streak is protected once a week.")
                              : String(localized: "Streak protection used — it's back within a week."),
                              systemImage: "shield.fill")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.center)
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            Text("Next puzzle in \(AppModel.timeUntilNextDaily(from: context.date))")
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(Theme.secondaryText)
                                .monospacedDigit()
                        }
                    }
                    ShareLink(item: DailyShare.text(level: level, moves: moves, stars: stars, streak: app.dailyStreak)) {
                        Label("Share Result", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button {
                        app.path = []
                    } label: {
                        Label("Home", systemImage: "house.fill")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                } else if let next {
                    switch app.lockState(next) {
                    case .needsPurchase:
                        UpsellCard()
                    default:
                        Button {
                            if !app.path.isEmpty { app.path.removeLast() }
                            app.open(next)
                        } label: {
                            Label("Next Level", systemImage: "arrow.right")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction) // Return
                    }
                } else {
                    Text("You finished every level. Thanks for playing!")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 22) { links }
                    VStack(spacing: 14) { links }
                }
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.7))
                .padding(.top, 4)
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: 360)
        .background(Theme.paper, in: .rect(cornerRadius: 28))
        .shadow(color: .black.opacity(0.2), radius: 24, y: 10)
        .padding(24)
        .task { await revealStars() }
    }

    @ViewBuilder private var links: some View {
        Button(action: replay) {
            Label("Replay", systemImage: "arrow.counterclockwise")
        }
        Button(action: watchSolution) {
            Label("Solution", systemImage: "play.circle")
        }
        .accessibilityLabel("Watch a par solution")
        Button {
            app.path = [.levels]
        } label: {
            Label("All Levels", systemImage: "square.grid.3x3")
        }
    }

    /// Lands the earned stars one at a time (all at once with Reduce Motion).
    private func revealStars() async {
        guard !reduceMotion else { shownStars = stars; return }
        for i in 1...max(stars, 1) where i <= stars {
            try? await Task.sleep(for: .milliseconds(i == 1 ? 250 : 300))
            withAnimation(.spring(duration: 0.35, bounce: 0.5)) { shownStars = i }
            Feedback.shared.play(.select)
        }
    }
}

/// Shown on the win screen once the player reaches the end of the free levels:
/// previews the locked worlds and lets them buy without leaving the level.
private struct UpsellCard: View {
    @Environment(AppModel.self) private var app
    @Environment(StoreManager.self) private var store
    @ScaledMetric(relativeTo: .headline) private var tile: CGFloat = 40

    var body: some View {
        let free = UnlockPolicy.freeLevelCount
        let lockedCount = app.levels.count - free
        let lockedWorlds = LevelCatalog.worlds.filter { world in
            app.levels(inWorld: world.number).contains { $0.number > free }
        }
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text("\(lockedCount) more puzzles await")
                    .font(Theme.display(21, relativeTo: .title3))
                    .foregroundStyle(Theme.ink)
                Text("You've reached the end of the free levels.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
            }
            .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                ForEach(lockedWorlds) { world in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Theme.worldColor(world.number))
                            .frame(width: tile, height: tile)
                            .overlay(
                                Text("\(world.number)")
                                    .font(.system(.headline, design: .rounded, weight: .bold))
                                    .foregroundStyle(Theme.ink)
                            )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(world.displayName)
                                .font(.system(.headline, design: .rounded))
                                .foregroundStyle(Theme.ink)
                            Text(world.displaySubtitle)
                                .font(.system(.caption, design: .rounded))
                                .foregroundStyle(Theme.secondaryText)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(12)
            .background(Theme.surface.opacity(0.6), in: .rect(cornerRadius: 16))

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

            Text("One-time purchase · No ads · No subscription")
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
        }
        .alert("Store", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK") { store.message = nil }
        } message: {
            Text(store.message ?? "")
        }
    }
}
