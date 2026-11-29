import ShadowCore
import SwiftUI

struct LevelSelectView: View {
    @Environment(AppModel.self) private var model
    @Environment(StoreManager.self) private var store

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var tileWidth: CGFloat = 64
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: min(tileWidth, 150), maximum: max(90, min(tileWidth, 150) * 1.4)), spacing: 12)]
    }

    /// The level to highlight: the first unlocked one the player hasn't solved yet.
    private var nextLevel: Level? {
        guard let level = model.continueLevel, model.stars[level.id] == nil else { return nil }
        return level
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(LevelCatalog.worlds) { world in
                        section(world)
                    }
                    EndlessSection()
                }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .onAppear {
                if let next = nextLevel, next.number > 8 { proxy.scrollTo(next.id, anchor: .center) }
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle("Levels")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func section(_ world: WorldInfo) -> some View {
        let levels = model.levels(inWorld: world.number)
        let earned = levels.compactMap { model.stars[$0.id] }.reduce(0, +)
        let playable = levels.filter { model.lockState($0) != .needsPurchase }
        let paid = levels.filter { model.lockState($0) == .needsPurchase }
        VStack(alignment: .leading, spacing: 12) {
            let header = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            header {
                VStack(alignment: .leading, spacing: 2) {
                    Text("World \(world.number) · \(world.displayName)")
                        .font(Theme.display(21, relativeTo: .title3))
                    Text(world.displaySubtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                if playable.isEmpty {
                    Label("Full game", systemImage: "lock.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                } else {
                    Label("\(earned)/\(playable.count * 3)", systemImage: "star.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .labelStyle(.titleAndIcon)
                }
            }
            if !playable.isEmpty {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(playable) { level in
                        LevelTile(level: level, state: model.lockState(level), stars: model.stars[level.id] ?? 0,
                                  world: world.number, isNext: level.id == nextLevel?.id) {
                            model.open(level)
                        }
                        .id(level.id)
                    }
                }
            }
            if !paid.isEmpty {
                FullGameBanner(world: world, levels: paid, wholeWorld: playable.isEmpty,
                               price: store.product?.displayPrice) {
                    model.showStore = true
                }
            }
        }
    }
}

private struct LevelTile: View {
    let level: Level
    let state: UnlockPolicy.State
    let stars: Int
    let world: Int
    var isNext = false
    let action: () -> Void
    @ScaledMetric(relativeTo: .title2) private var tileHeight: CGFloat = 80
    @ScaledMetric(relativeTo: .title2) private var silhouetteHeight: CGFloat = 30

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                switch state {
                case .unlocked:
                    // A preview of the shadow to build (both walls for Twin Suns).
                    HStack(spacing: 4) {
                        ForEach(Array(SilhouetteCache.silhouettes(for: level).enumerated()), id: \.offset) { _, grid in
                            SilhouetteView(cells: grid)
                        }
                    }
                    .frame(height: silhouetteHeight)
                    .padding(.top, 4)
                    HStack(spacing: 4) {
                        Text("\(level.index)")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.ink)
                        StarsView(count: stars, size: 8)
                    }
                case .needsPrevious:
                    Image(systemName: "lock.fill").foregroundStyle(Theme.ink.opacity(0.35))
                case .needsPurchase:
                    Image(systemName: "cart.fill").foregroundStyle(Theme.accent)
                }
            }
            .frame(maxWidth: .infinity, minHeight: tileHeight)
            .background(state == .unlocked ? Theme.worldColor(world) : Theme.surface.opacity(0.6),
                        in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(isNext ? Theme.accent : Theme.ink.opacity(0.08), lineWidth: isNext ? 3 : 1))
            .overlay(alignment: .top) {
                if isNext {
                    Text("NEXT")
                        .font(.system(.caption2, design: .rounded, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.accentFill, in: .capsule)
                        .offset(y: -8)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(state == .needsPrevious)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        switch state {
        case .unlocked: isNext
            ? String(localized: "Level \(level.index), next to play")
            : String(localized: "Level \(level.index), \(stars) stars")
        case .needsPrevious: String(localized: "Level \(level.index), locked. Finish the previous level first.")
        case .needsPurchase: String(localized: "Level \(level.index), part of the full game")
        }
    }
}

/// Replaces the tiles of levels that need the Full Game with a single card per world.
private struct FullGameBanner: View {
    let world: WorldInfo
    let levels: [Level]
    /// True when the whole world is behind the purchase.
    let wholeWorld: Bool
    let price: String?
    let action: () -> Void
    @ScaledMetric(relativeTo: .headline) private var badge: CGFloat = 52

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Theme.worldColor(world.number))
                    .frame(width: badge, height: badge)
                    .overlay(Image(systemName: "lock.fill").font(.title3).foregroundStyle(Theme.secondaryText))
                VStack(alignment: .leading, spacing: 3) {
                    Text(wholeWorld ? String(localized: "Part of the full game") : String(localized: "\(levels.count) more levels in the full game"))
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Theme.ink)
                    Text(detail)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(price.map { String(localized: "Unlock · \($0)") } ?? String(localized: "Unlock"))
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.accentFill, in: .capsule)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface.opacity(0.7), in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wholeWorld
            ? String(localized: "World \(world.number), \(world.displayName), part of the full game. \(levels.count) levels.")
            : String(localized: "\(levels.count) more World \(world.number) levels in the full game."))
        .accessibilityHint("Opens the store")
        .accessibilityAddTraits(.isButton)
    }

    private var detail: String {
        if wholeWorld { return String(localized: "\(levels.count) puzzles · \(world.displaySubtitle)") }
        guard let first = levels.first?.index, let last = levels.last?.index else { return "" }
        return String(localized: "Levels \(first)–\(last)")
    }
}

/// Endless mode at the end of the level list: three difficulties, or an unlock card.
private struct EndlessSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Endless", systemImage: "infinity")
                    .font(Theme.display(21, relativeTo: .title3))
                    .foregroundStyle(Theme.ink)
                Text("New puzzles, as many as you like")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            if model.endlessAvailable {
                ForEach(LevelGenerator.Difficulty.allCases, id: \.self) { difficulty in
                    Button {
                        model.openEndless(difficulty)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: ["leaf.fill", "puzzlepiece.fill", "flame.fill"][difficulty.rawValue])
                                .foregroundStyle(Theme.accent)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(difficulty.title)
                                    .font(.system(.headline, design: .rounded))
                                    .foregroundStyle(Theme.ink)
                                Text(difficulty.summary)
                                    .font(.system(.caption, design: .rounded))
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .padding(14)
                        .background(Theme.surface.opacity(0.7), in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            } else {
                Button {
                    model.showStore = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.fill").foregroundStyle(Theme.secondaryText).frame(width: 28)
                        Text("Unlimited puzzles in the full game")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Text("Unlock")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Theme.accentFill, in: .capsule)
                    }
                    .padding(14)
                    .background(Theme.surface.opacity(0.7), in: .rect(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the store")
            }
        }
    }
}
