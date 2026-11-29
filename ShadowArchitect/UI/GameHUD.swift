import ShadowCore
import SwiftUI

// The game screen's status bar, match ring, hint banner and solution-replay bar.

// MARK: - Status

struct StatusBar: View {
    let game: GameModel
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .headline) private var thumbScaled: CGFloat = 54
    @ScaledMetric(relativeTo: .headline) private var ringScaled: CGFloat = 46
    private var thumb: CGFloat { min(thumbScaled, 76) }
    private var ring: CGFloat { min(ringScaled, 64) }

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(game.targets.enumerated()), id: \.offset) { k, target in
                let matched = game.scores[k] >= MatchEvaluator.solvedThreshold
                if let img = MaskRenderer.image(current: game.masks[k], ghost: game.preview?.masks?[k],
                                                target: target, matched: matched,
                                                mirrored: game.level.lights[k].wall == .left, pixelsPerSample: 4,
                                                background: Theme.wall, crop: true, dark: colorScheme == .dark) {
                    Image(decorative: img, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: thumb, height: thumb)
                        .clipShape(.rect(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink.opacity(0.1)))
                        .overlay(alignment: .bottomTrailing) {
                            if matched {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: thumb * 0.3, weight: .bold))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, Color(uiColor: Theme.targetMatched))
                                    .offset(x: thumb * 0.08, y: thumb * 0.08)
                            }
                        }
                        .accessibilityHidden(true)
                        .tutorialAnchor(.target, isActive: k == 0)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Moves \(game.state.moveCount)")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                detailText
                    .font(.system(.caption, design: .rounded, weight: game.preview == nil ? .regular : .semibold))
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            ProgressRing(value: game.matchScore, preview: game.preview?.score, solved: game.solved,
                         closeness: game.closeness, pulse: game.closenessRevision)
                .frame(width: ring, height: ring)
                .tutorialAnchor(.match)
        }
        .padding(10)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Shadow \(Int((game.matchScore * 100).rounded())) percent matched, \(game.state.moveCount) moves, par \(game.level.par)")
    }
}

extension StatusBar {
    /// "Par 6", or while previewing a rotation "62% → 81%" / "Can't turn here".
    @ViewBuilder var detailText: some View {
        let now = Int((game.matchScore * 100).rounded())
        if let preview = game.preview {
            if let score = preview.score {
                let next = Int((score * 100).rounded())
                Text("\(now)% → \(next)%")
                    .foregroundStyle(next > now ? Color(uiColor: Theme.targetMatched) : next < now ? Color(uiColor: Theme.target) : Theme.ink)
            } else {
                Text("Can't turn here").foregroundStyle(Color(uiColor: Theme.target))
            }
        } else if !game.solved && game.closeness > 0 {
            Text(game.closeness == 2 ? "Par \(game.level.par) · Almost there!" : "Par \(game.level.par) · Getting warmer")
                .foregroundStyle(Theme.accentText)
        } else {
            Text("Par \(game.level.par)").foregroundStyle(Theme.secondaryText)
        }
    }
}

/// The shadow match as a ring with the percentage inside (a check once solved).
/// While previewing a rotation, a faint arc shows where the match would go.
struct ProgressRing: View {
    let value: Double
    var preview: Double?
    let solved: Bool
    /// 0–2: glows warmer as the shadow gets closer (see GameModel.closeness).
    var closeness = 0
    /// Changes each time closeness rises, to pulse the ring once.
    var pulse = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ring
            .shadow(color: Theme.accent.opacity(solved ? 0 : [0, 0.35, 0.7][closeness]),
                    radius: closeness == 2 ? 8 : 5)
            .animation(.easeOut(duration: 0.3), value: closeness)
            .phaseAnimator([1.0, 1.18, 1.0], trigger: pulse) { content, scale in
                content.scaleEffect(reduceMotion ? 1 : scale)
            } animation: { _ in .spring(duration: 0.22) }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(Theme.ink.opacity(0.1), lineWidth: 5)
            if let preview {
                Circle()
                    .trim(from: 0, to: preview)
                    .stroke(Theme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Circle()
                .trim(from: 0, to: value)
                .stroke(solved ? Color(uiColor: Theme.targetMatched) : Theme.accent,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.25), value: value)
            if solved {
                Image(systemName: "checkmark").font(.headline.bold()).foregroundStyle(Color(uiColor: Theme.targetMatched))
            } else {
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .padding(6)
            }
        }
    }
}

struct HintBanner: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb.fill").foregroundStyle(Theme.accent)
            Text(text)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: dismiss) { Image(systemName: "xmark").font(.caption.bold()) }
                .foregroundStyle(Theme.secondaryText)
                .accessibilityLabel("Dismiss hint")
        }
        .padding(12)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 14))
    }
}

// MARK: - Demo

/// Replaces the controls while the game shows a solution.
struct DemoBar: View {
    let game: GameModel
    let finding: Bool

    var body: some View {
        HStack(spacing: 12) {
            if finding {
                ProgressView()
                Text("Finding a solution…")
            } else if game.demoFinished {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(uiColor: Theme.targetMatched))
                Text("Solved in \(game.demoLength) moves")
            } else {
                Image(systemName: "play.circle.fill").foregroundStyle(Theme.accent)
                Text("Move \(game.state.moveCount) of \(game.demoLength)")
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            if !finding {
                Button {
                    withAnimation { game.stopDemo() }
                } label: {
                    Text(game.demoFinished ? String(localized: "Try It Yourself") : String(localized: "Stop"))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(game.demoFinished ? Theme.accentFill : Theme.surface.opacity(0.85), in: .capsule)
                        .foregroundStyle(game.demoFinished ? .white : Theme.ink)
                }
            }
        }
        .font(.system(.subheadline, design: .rounded, weight: .semibold))
        .foregroundStyle(Theme.ink)
        .padding(12)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .contain)
    }
}
