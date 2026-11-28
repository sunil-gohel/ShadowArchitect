import ShadowCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(StoreManager.self) private var store
    @State private var showSettings = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(uiColor: Theme.sky(world: 1).0), Theme.paper], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            CenteredScrollView {
            VStack(spacing: 28) {
                Spacer()
                LogoMark()
                    .frame(width: typeSize.isAccessibilitySize ? 96 : 150, height: typeSize.isAccessibilitySize ? 96 : 150)
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text("Shadow Architect")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text("Turn the blocks. Shape the shadow.")
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }
                .multilineTextAlignment(.center)

                Spacer()

                VStack(spacing: 12) {
                    if let next = model.continueLevel {
                        Button {
                            model.open(next)
                        } label: {
                            Label(model.totalStars == 0 ? "Play" : "Continue · Level \(next.number)", systemImage: "play.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                    if model.dailyAvailable {
                        // Re-evaluated every minute, so the countdown ticks and the button resets at midnight.
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            let solved = model.dailySolvedToday
                            let countdown = AppModel.timeUntilNextDaily(from: context.date)
                            Button {
                                model.openDaily()
                            } label: {
                                VStack(spacing: 2) {
                                    HStack(spacing: 8) {
                                        Image(systemName: solved ? "checkmark.circle.fill" : "calendar")
                                        Text("Daily Puzzle")
                                        if model.dailyStreak > 0 {
                                            Label("\(model.dailyStreak)", systemImage: "flame.fill")
                                                .labelStyle(.titleAndIcon)
                                                .foregroundStyle(Theme.accent)
                                                .monospacedDigit()
                                        }
                                    }
                                    if solved {
                                        Text("Done · next in \(countdown)")
                                            .font(.system(.caption, design: .rounded, weight: .medium))
                                            .foregroundStyle(Theme.ink.opacity(0.6))
                                            .monospacedDigit()
                                    }
                                }
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .accessibilityLabel(solved
                                ? "Daily puzzle, solved today. Next puzzle in \(countdown). \(model.dailyStreak) day streak"
                                : "Daily puzzle, \(model.dailyStreak) day streak")
                        }
                    }
                    Button {
                        model.path.append(.levels)
                    } label: {
                        Label("Levels", systemImage: "square.grid.3x3.fill")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    if !store.isPurchased {
                        Button {
                            model.showStore = true
                        } label: {
                            Label("Unlock Full Game", systemImage: "lock.open.fill")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(.horizontal, 24)

                HStack(spacing: 6) {
                    Image(systemName: "star.fill").foregroundStyle(Theme.accent)
                    Text("\(model.totalStars) / \(model.maxStars)")
                        .monospacedDigit()
                }
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.7))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(model.totalStars) of \(model.maxStars) stars collected")

                Spacer(minLength: 12)
            }
            .padding()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                }
                .accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }
}

/// The app's mark: a block casting a long shadow onto a wall.
struct LogoMark: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let r = CGRect(x: 0, y: 0, width: s, height: s)
            ctx.fill(Path(roundedRect: r, cornerRadius: s * 0.22), with: .color(Theme.paper))
            // Shadow silhouette.
            var shadow = Path()
            shadow.addRect(CGRect(x: s * 0.18, y: s * 0.22, width: s * 0.22, height: s * 0.5))
            shadow.addRect(CGRect(x: s * 0.18, y: s * 0.50, width: s * 0.48, height: s * 0.22))
            ctx.fill(shadow, with: .color(Theme.ink.opacity(0.75)))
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
        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
    }
}
