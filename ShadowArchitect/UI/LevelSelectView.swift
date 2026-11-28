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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(LevelCatalog.worlds) { world in
                    section(world)
                }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle("Levels")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func section(_ world: WorldInfo) -> some View {
        let levels = model.levels(inWorld: world.number)
        let earned = levels.compactMap { model.stars[$0.id] }.reduce(0, +)
        VStack(alignment: .leading, spacing: 12) {
            let header = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            header {
                VStack(alignment: .leading, spacing: 2) {
                    Text("World \(world.number) · \(world.name)")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                    Text(world.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                Label("\(earned)/\(levels.count * 3)", systemImage: "star.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .labelStyle(.titleAndIcon)
            }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(levels) { level in
                    LevelTile(level: level, state: model.lockState(level), stars: model.stars[level.id] ?? 0,
                              world: world.number) {
                        model.open(level)
                    }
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
    let action: () -> Void
    @ScaledMetric(relativeTo: .title2) private var tileHeight: CGFloat = 72

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                switch state {
                case .unlocked:
                    Text("\(level.index)")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    StarsView(count: stars, size: 10)
                case .needsPrevious:
                    Image(systemName: "lock.fill").foregroundStyle(Theme.ink.opacity(0.35))
                case .needsPurchase:
                    Image(systemName: "cart.fill").foregroundStyle(Theme.accent)
                }
            }
            .frame(maxWidth: .infinity, minHeight: tileHeight)
            .background(state == .unlocked ? Theme.worldColor(world) : Color.white.opacity(0.6),
                        in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.ink.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .disabled(state == .needsPrevious)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        switch state {
        case .unlocked: "Level \(level.index), \(stars) stars"
        case .needsPrevious: "Level \(level.index), locked. Finish the previous level first."
        case .needsPurchase: "Level \(level.index), part of the full game"
        }
    }
}
