import ShadowCore
import SwiftUI

struct GameView: View {
    let level: Level
    @Environment(AppModel.self) private var app
    @State private var game: GameModel
    @State private var showWin = false
    @State private var hintVisible: Bool
    @State private var confirmRestart = false

    init(level: Level) {
        self.level = level
        _game = State(initialValue: GameModel(level: level))
        _hintVisible = State(initialValue: level.hint != nil)
    }

    var body: some View {
        ZStack {
            GameSceneView(model: game, revision: game.revision, blockedRevision: game.blockedRevision)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                StatusBar(game: game)
                if hintVisible, let hint = level.hint {
                    HintBanner(text: hint) { withAnimation { hintVisible = false } }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
                ControlPanel(game: game)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: 640)

            if showWin {
                Color.black.opacity(0.25).ignoresSafeArea()
                WinView(level: level, moves: game.state.moveCount, stars: game.state.stars,
                        replay: replay)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .navigationTitle("\(level.world)-\(level.index) · \(level.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    // Only ask when there is progress to lose.
                    if game.state.moveCount > 0 && !game.solved { confirmRestart = true } else { replay() }
                } label: { Image(systemName: "arrow.counterclockwise") }
                    .accessibilityLabel("Restart level")
            }
        }
        .confirmationDialog("Restart this level?", isPresented: $confirmRestart, titleVisibility: .visible) {
            Button("Restart", role: .destructive) { replay() }
        } message: {
            Text("Your \(game.state.moveCount) moves will be lost.")
        }
        .onChange(of: game.solved) { _, solved in
            guard solved else { return }
            app.recordCompletion(level, stars: game.state.stars)
            Task {
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation(.spring(duration: 0.4)) { showWin = true }
            }
        }
    }

    private func replay() {
        withAnimation { showWin = false }
        game.reset()
    }
}

// MARK: - Status

private struct StatusBar: View {
    let game: GameModel

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(game.targets.enumerated()), id: \.offset) { k, target in
                let matched = game.scores[k] >= MatchEvaluator.solvedThreshold
                if let img = MaskRenderer.image(current: game.masks[k], target: target, matched: matched,
                                                mirrored: game.level.lights[k].wall == .left, pixelsPerSample: 4,
                                                background: Theme.wall, crop: true) {
                    Image(decorative: img, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 54, height: 54)
                        .clipShape(.rect(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink.opacity(0.1)))
                        .accessibilityHidden(true)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Int((game.matchScore * 100).rounded()))% match")
                    .font(.system(.headline, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(game.solved ? Color(uiColor: Theme.targetMatched) : Theme.ink)
                Text("Moves \(game.state.moveCount) · Par \(game.level.par)")
                    .font(.system(.caption, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
            Spacer(minLength: 0)
            ProgressRing(value: game.matchScore, solved: game.solved)
                .frame(width: 36, height: 36)
        }
        .padding(10)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Shadow \(Int((game.matchScore * 100).rounded())) percent matched, \(game.state.moveCount) moves, par \(game.level.par)")
    }
}

private struct ProgressRing: View {
    let value: Double
    let solved: Bool

    var body: some View {
        ZStack {
            Circle().stroke(Theme.ink.opacity(0.1), lineWidth: 5)
            Circle()
                .trim(from: 0, to: value)
                .stroke(solved ? Color(uiColor: Theme.targetMatched) : Theme.accent,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.25), value: value)
            if solved {
                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Color(uiColor: Theme.targetMatched))
            }
        }
    }
}

private struct HintBanner: View {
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
                .foregroundStyle(Theme.ink.opacity(0.5))
                .accessibilityLabel("Dismiss hint")
        }
        .padding(12)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 14))
    }
}

// MARK: - Controls

private struct ControlPanel: View {
    let game: GameModel

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                    if game.pieceCount > 1 {
                        ForEach(0..<game.pieceCount, id: \.self) { i in
                            Button { game.select(i) } label: {
                                Circle()
                                    .fill(Color(uiColor: Theme.pieceColors[i % Theme.pieceColors.count]))
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().stroke(.white, lineWidth: game.selected == i ? 3 : 0))
                                    .shadow(color: .black.opacity(game.selected == i ? 0.3 : 0), radius: 3)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Select piece \(i + 1)")
                            .accessibilityAddTraits(game.selected == i ? .isSelected : [])
                        }
                    }
                    Spacer(minLength: 0)
                    ForEach(Array(game.level.lights.enumerated()), id: \.offset) { k, light in
                        if light.isAdjustable {
                            Button { game.cycleLight(k) } label: {
                                Label("Sun \(sunLabel(game.state.lightPresets[k], of: light.presets.count))",
                                      systemImage: "sun.max.fill")
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .frame(height: 44)
                                    .background(Color.yellow.opacity(0.35), in: .capsule)
                            }
                            .foregroundStyle(Theme.ink)
                            .accessibilityLabel("Change light angle")
                        }
                    }
                    Button { game.undo() } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(height: 44)
                            .background(.white.opacity(0.85), in: .capsule)
                    }
                    .foregroundStyle(Theme.ink)
                    .disabled(!game.state.canUndo)
                    .opacity(game.state.canUndo ? 1 : 0.45)
                    .buttonRepeatBehavior(.enabled)
            }

            HStack(alignment: .center, spacing: 12) {
                MovePad(game: game)
                Spacer(minLength: 0)
                RotatePad(game: game)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 22))
        .disabled(game.solved)
    }

    private func sunLabel(_ preset: Int, of count: Int) -> String {
        // Presets run left -> center -> right.
        count == 3 ? ["◀︎", "●", "▶︎"][preset] : "\(preset + 1)"
    }
}

private struct PadButton: View {
    let symbol: String
    let label: String
    var text: String?
    var axis: ShadowCore.Axis?
    var hint: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let text {
                    Text(text).font(.system(.caption, design: .rounded, weight: .bold))
                } else if let axis {
                    RotationGlyph(symbol: symbol, axis: axis)
                } else {
                    Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                }
            }
            .frame(width: 46, height: 46)
            .background(.white.opacity(0.85), in: .rect(cornerRadius: 12))
            .foregroundStyle(Theme.ink)
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
    }
}

/// A rotation arrow drawn around its axis, as seen from the front:
/// Tip turns around a left–right axis, Spin around a vertical axis, Roll around the axis pointing at you.
private struct RotationGlyph: View {
    let symbol: String
    let axis: ShadowCore.Axis

    var body: some View {
        ZStack {
            switch axis {
            case .x:
                Capsule().fill(Theme.accent).frame(width: 30, height: 2.5)
            case .y:
                Capsule().fill(Theme.accent).frame(width: 2.5, height: 30)
            case .z:
                Circle().fill(Theme.accent).frame(width: 6, height: 6)
            }
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .scaleEffect(x: axis == .x ? 0.5 : 1, y: axis == .y ? 0.5 : 1)
        }
        .frame(width: 30, height: 30)
    }
}

private struct MovePad: View {
    let game: GameModel

    var body: some View {
        HStack(spacing: 8) {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    Color.clear.frame(width: 46, height: 46)
                    PadButton(symbol: "arrow.up", label: "Move up") { game.translate(0, 1, 0) }
                    Color.clear.frame(width: 46, height: 46)
                }
                GridRow {
                    PadButton(symbol: "arrow.left", label: "Move left") { game.translate(-1, 0, 0) }
                    PadButton(symbol: "arrow.down", label: "Move down") { game.translate(0, -1, 0) }
                    PadButton(symbol: "arrow.right", label: "Move right") { game.translate(1, 0, 0) }
                }
            }
            if game.showsDepthControls {
                VStack(spacing: 4) {
                    PadButton(symbol: "arrow.up.left", label: "Move toward the back wall", text: "Back") { game.translate(0, 0, -1) }
                    PadButton(symbol: "arrow.down.right", label: "Move toward you", text: "Front") { game.translate(0, 0, 1) }
                }
            }
        }
    }
}

private struct RotatePad: View {
    let game: GameModel

    var body: some View {
        // Tip = around the left-right axis, Spin = around the vertical axis, Roll = around the axis facing the wall.
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            GridRow {
                ForEach(["Tip", "Spin", "Roll"], id: \.self) { name in
                    Text(name)
                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }
            }
            GridRow {
                PadButton(symbol: "arrow.counterclockwise", label: "Tip backward", axis: .x,
                          hint: "Turns the piece around its left-right axis") { game.rotate(.x, positive: true) }
                PadButton(symbol: "arrow.counterclockwise", label: "Spin left", axis: .y,
                          hint: "Turns the piece around its vertical axis") { game.rotate(.y, positive: true) }
                PadButton(symbol: "arrow.counterclockwise", label: "Roll left", axis: .z,
                          hint: "Turns the piece around the axis facing the wall") { game.rotate(.z, positive: true) }
            }
            GridRow {
                PadButton(symbol: "arrow.clockwise", label: "Tip forward", axis: .x,
                          hint: "Turns the piece around its left-right axis") { game.rotate(.x, positive: false) }
                PadButton(symbol: "arrow.clockwise", label: "Spin right", axis: .y,
                          hint: "Turns the piece around its vertical axis") { game.rotate(.y, positive: false) }
                PadButton(symbol: "arrow.clockwise", label: "Roll right", axis: .z,
                          hint: "Turns the piece around the axis facing the wall") { game.rotate(.z, positive: false) }
            }
        }
    }
}
