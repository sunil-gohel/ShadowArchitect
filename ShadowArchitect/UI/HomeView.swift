import ShadowCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false
    @State private var showStats = false
    /// The logo only animates while the home screen is showing.
    @State private var isVisible = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(uiColor: Theme.sky(world: 1).0), Theme.paper], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            CenteredScrollView {
            VStack(spacing: 28) {
                Spacer()
                LogoMark(animated: isVisible)
                    .frame(width: typeSize.isAccessibilitySize ? 96 : 150, height: typeSize.isAccessibilitySize ? 96 : 150)
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text("Shadow Architect")
                        .font(Theme.display(36, relativeTo: .largeTitle))
                        .foregroundStyle(Theme.ink)
                    Text("Turn the blocks. Shape the shadow.")
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                }
                .multilineTextAlignment(.center)

                Spacer()

                VStack(spacing: 12) {
                    if model.dailyAvailable {
                        DailyCard()
                    }
                    if let next = model.continueLevel {
                        Button {
                            model.open(next)
                        } label: {
                            Label(model.totalStars == 0 ? String(localized: "Play") : String(localized: "Continue · Level \(next.number)"), systemImage: "play.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                    Button {
                        model.path.append(.levels)
                    } label: {
                        Label("Levels", systemImage: "square.grid.3x3.fill")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.horizontal, 24)

                WorldProgressRow()

                Spacer(minLength: 12)
            }
            .padding()
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showStats = true
                } label: {
                    Image(systemName: "chart.bar.fill")
                }
                .accessibilityLabel("Stats")
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                }
                .accessibilityLabel("Settings")
            }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .sheet(isPresented: $showSettings) {
            SettingsView().appAppearance()
        }
        .sheet(isPresented: $showStats) {
            StatsView().appAppearance()
        }
    }
}

/// The app's mark: a block casting a long shadow onto a wall.
struct LogoMark: View {
    /// Home screen only: a small sun drifts and the shadow leans away from it, like a sundial.
    var animated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let cycle: Double = 10 // seconds for the sun to go across and back

    var body: some View {
        Group {
            if animated && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    canvas(phase: sin(2 * .pi * t / Self.cycle), showSun: true)
                }
            } else {
                canvas(phase: 0, showSun: false)
            }
        }
        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
    }

    /// `phase` runs from -1 (sun on the left) to 1 (sun on the right).
    private func canvas(phase: Double, showSun: Bool) -> some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let r = CGRect(x: 0, y: 0, width: s, height: s)
            let tile = Path(roundedRect: r, cornerRadius: s * 0.22)
            ctx.fill(tile, with: .color(Theme.fixedPaper))
            ctx.clip(to: tile)

            // Sun.
            if showSun {
                let sunR = s * 0.055
                let sun = CGRect(x: s * (0.5 + 0.3 * phase) - sunR, y: s * 0.1 - sunR, width: sunR * 2, height: sunR * 2)
                ctx.fill(Path(ellipseIn: sun.insetBy(dx: -sunR * 0.6, dy: -sunR * 0.6)),
                         with: .color(Color(red: 1.0, green: 0.80, blue: 0.22).opacity(0.25)))
                ctx.fill(Path(ellipseIn: sun), with: .color(Color(red: 1.0, green: 0.80, blue: 0.22)))
            }

            // Shadow silhouette, leaning away from the sun (pivoting at its base).
            var shadow = Path()
            shadow.addRect(CGRect(x: s * 0.18, y: s * 0.22, width: s * 0.22, height: s * 0.5))
            shadow.addRect(CGRect(x: s * 0.18, y: s * 0.50, width: s * 0.48, height: s * 0.22))
            let base = s * 0.72, lean = 0.25 * phase
            let shear = CGAffineTransform(a: 1, b: 0, c: lean, d: 1, tx: -lean * base, ty: 0)
            ctx.fill(shadow.applying(shear), with: .color(Theme.fixedInk.opacity(0.75)))

            // Block (isometric cube).
            let cx = s * 0.66, cy = s * 0.50, e = s * 0.17
            var top = Path()
            top.move(to: CGPoint(x: cx, y: cy - e))
            top.addLine(to: CGPoint(x: cx + e, y: cy - e * 0.5))
            top.addLine(to: CGPoint(x: cx, y: cy))
            top.addLine(to: CGPoint(x: cx - e, y: cy - e * 0.5))
            top.closeSubpath()
            var left = Path()
            left.move(to: CGPoint(x: cx - e, y: cy - e * 0.5))
            left.addLine(to: CGPoint(x: cx, y: cy))
            left.addLine(to: CGPoint(x: cx, y: cy + e))
            left.addLine(to: CGPoint(x: cx - e, y: cy + e * 0.5))
            left.closeSubpath()
            var right = Path()
            right.move(to: CGPoint(x: cx + e, y: cy - e * 0.5))
            right.addLine(to: CGPoint(x: cx, y: cy))
            right.addLine(to: CGPoint(x: cx, y: cy + e))
            right.addLine(to: CGPoint(x: cx + e, y: cy + e * 0.5))
            right.closeSubpath()
            ctx.fill(top, with: .color(Color(red: 1.0, green: 0.74, blue: 0.45)))
            ctx.fill(left, with: .color(Theme.accent))
            ctx.fill(right, with: .color(Color(red: 0.80, green: 0.40, blue: 0.18)))
        }
    }
}

/// One compact progress meter per world; tapping opens the level list.
private struct WorldProgressRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            model.path.append(.levels)
        } label: {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 12),
                                count: typeSize.isAccessibilitySize ? 2 : LevelCatalog.worlds.count)
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(LevelCatalog.worlds) { world in
                    WorldProgress(world: world)
                }
            }
            .padding(12)
            .background(Theme.surface.opacity(0.55), in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 420)
        .padding(.horizontal, 24)
        .accessibilityHint("Opens the level list")
    }
}

private struct WorldProgress: View {
    let world: WorldInfo
    @Environment(AppModel.self) private var model

    var body: some View {
        let levels = model.levels(inWorld: world.number)
        let done = levels.filter { model.stars[$0.id] != nil }.count
        let locked = !levels.isEmpty && levels.allSatisfy { model.lockState($0) == .needsPurchase }
        let fraction = levels.isEmpty ? 0 : Double(done) / Double(levels.count)

        VStack(alignment: .leading, spacing: 5) {
            Text(world.displayName)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(locked ? 0.45 : 0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.ink.opacity(0.08))
                    Capsule()
                        .fill(Color(uiColor: Theme.sky(world: world.number).0).mix(with: Theme.ink, by: 0.25))
                        .frame(width: max(fraction > 0 ? 6 : 0, geo.size.width * fraction))
                }
            }
            .frame(height: 6)
            Group {
                if locked {
                    Label("Locked", systemImage: "lock.fill")
                } else if done == levels.count {
                    Label("Done", systemImage: "checkmark")
                } else {
                    Text("\(done)/\(levels.count)")
                }
            }
            .font(.system(.caption2, design: .rounded, weight: .medium))
            .foregroundStyle(Theme.secondaryText)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(locked
            ? String(localized: "World \(world.number), \(world.displayName), part of the full game")
            : String(localized: "World \(world.number), \(world.displayName), \(done) of \(levels.count) levels solved"))
    }
}

/// Today's daily puzzle as a card: streak, protection, and status or countdown.
private struct DailyCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Re-evaluated every minute, so the countdown ticks and the card resets at midnight.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let solved = model.dailySolvedToday
            let countdown = AppModel.timeUntilNextDaily(from: context.date)
            let streak = model.dailyStreak
            Button {
                model.openDaily()
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(solved ? Color(uiColor: Theme.targetMatched).opacity(0.18) : Theme.accent.opacity(0.18))
                        Image(systemName: solved ? "checkmark" : "calendar")
                            .font(.system(.title3, weight: .bold))
                            .foregroundStyle(solved ? Color(uiColor: Theme.targetMatched) : Theme.accentText)
                    }
                    .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("Daily Puzzle")
                                .font(Theme.display(18, relativeTo: .headline))
                                .foregroundStyle(Theme.ink)
                            if streak > 0 {
                                Label("\(streak)", systemImage: "flame.fill")
                                    .labelStyle(.titleAndIcon)
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .foregroundStyle(Theme.accentText)
                                    .monospacedDigit()
                                if model.streakInfo.protectionReady {
                                    Image(systemName: "shield.fill")
                                        .font(.caption)
                                        .foregroundStyle(Theme.secondaryText)
                                }
                            }
                        }
                        Group {
                            if model.streakNeedsToday {
                                Text("Streak saved yesterday · play today to keep it")
                                    .foregroundStyle(Theme.accentText)
                            } else if solved {
                                Text("Done · next in \(countdown)")
                                    .foregroundStyle(Theme.secondaryText)
                            } else {
                                Text("Today's puzzle is ready")
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(14)
                .frame(maxWidth: 320)
                .background(Theme.surface.opacity(0.8), in: .rect(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.ink.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText(solved: solved, countdown: countdown, streak: streak))
            .accessibilityAddTraits(.isButton)
        }
    }

    private func accessibilityText(solved: Bool, countdown: String, streak: Int) -> String {
        var parts = [String(localized: "Daily puzzle")]
        if streak > 0 { parts.append(String(localized: "\(streak) day streak")) }
        if model.streakNeedsToday {
            parts.append(String(localized: "streak saved yesterday, play today to keep it"))
        } else if solved {
            parts.append(String(localized: "solved today, next puzzle in \(countdown)"))
        } else {
            parts.append(String(localized: "today's puzzle is ready"))
        }
        return parts.joined(separator: ", ")
    }
}
