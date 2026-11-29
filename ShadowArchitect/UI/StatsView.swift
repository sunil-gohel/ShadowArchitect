import ShadowCore
import SwiftUI

/// Lifetime stats, opened from the home screen.
struct StatsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let s = app.stats
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    section("Levels") {
                        LazyVGrid(columns: columns, spacing: 12) {
                            StatTile(value: "\(s.levelsSolved)/\(s.levelsTotal)", label: "Levels solved", icon: "square.grid.3x3.fill")
                            StatTile(value: "\(s.stars)/\(s.maxStars)", label: "Stars", icon: "star.fill")
                            StatTile(value: "\(s.atPar)", label: "Solved at par (3 stars)", icon: "target")
                            StatTile(value: "\(s.perfectWorlds.count)/\(LevelCatalog.worlds.count)", label: "Perfect worlds", icon: "crown.fill")
                        }
                    }

                    section("Daily Puzzle") {
                        LazyVGrid(columns: columns, spacing: 12) {
                            StatTile(value: "\(s.currentStreak)", label: "Current streak", icon: "flame.fill")
                            StatTile(value: "\(s.bestStreak)", label: "Best streak", icon: "trophy.fill")
                            StatTile(value: "\(s.dailiesSolved)", label: "Dailies solved", icon: "calendar")
                        }
                    }

                    section("All Time") {
                        LazyVGrid(columns: columns, spacing: 12) {
                            StatTile(value: s.totalMoves.formatted(), label: "Moves made", icon: "hand.draw.fill")
                            StatTile(value: s.totalSolves.formatted(), label: "Puzzles solved (with replays)", icon: "checkmark.seal.fill")
                            StatTile(value: s.endlessSolved.formatted(), label: "Endless puzzles solved", icon: "infinity")
                        }
                    }

                    section("Worlds") {
                        VStack(spacing: 10) {
                            ForEach(s.perWorld, id: \.world.number) { row in
                                WorldRow(world: row.world, solved: row.solved, total: row.total, stars: row.stars,
                                         perfect: s.perfectWorlds.contains(row.world.number))
                            }
                        }
                    }
                }
                .padding()
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle("Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

private struct StatTile: View {
    let value: String
    let label: LocalizedStringKey
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text(value)
                .font(.system(.title, design: .rounded, weight: .bold))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.surface.opacity(0.7), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label) + Text(verbatim: ": \(value)"))
    }
}

private struct WorldRow: View {
    let world: WorldInfo
    let solved: Int
    let total: Int
    let stars: Int
    let perfect: Bool

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10)
                .fill(Theme.worldColor(world.number))
                .frame(width: 40, height: 40)
                .overlay(
                    Image(systemName: perfect ? "crown.fill" : "\(world.number).circle")
                        .foregroundStyle(Theme.ink)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(world.displayName)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("\(solved)/\(total) solved")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
            Label("\(stars)/\(total * 3)", systemImage: "star.fill")
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
        }
        .padding(12)
        .background(Theme.surface.opacity(0.7), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(perfect
            ? String(localized: "World \(world.number), \(world.displayName): \(solved) of \(total) solved, \(stars) of \(total * 3) stars, perfect")
            : String(localized: "World \(world.number), \(world.displayName): \(solved) of \(total) solved, \(stars) of \(total * 3) stars"))
    }
}
