import ShadowCore
import SwiftUI

struct GameView: View {
    let level: Level
    @Environment(AppModel.self) private var app
    @State private var game: GameModel
    @State private var showWin = false
    @State private var hintVisible: Bool
    @State private var confirmRestart = false
    @State private var findingSolution = false
    @State private var solutionMissing = false

    init(level: Level) {
        self.level = level
        _game = State(initialValue: GameModel(level: level))
        _hintVisible = State(initialValue: level.hint != nil)
    }

    var body: some View {
        ZStack {
            GameSceneView(model: game, revision: game.revision, blockedRevision: game.blockedRevision,
                          previewRevision: game.previewRevision)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                StatusBar(game: game)
                if hintVisible, let hint = level.hint {
                    HintBanner(text: hint) { withAnimation { hintVisible = false } }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
                if game.isDemo || findingSolution {
                    DemoBar(game: game, finding: findingSolution)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    ControlPanel(game: game)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: 640)

            if showWin {
                Color.black.opacity(0.25).ignoresSafeArea()
                WinView(level: level, moves: game.state.moveCount, stars: game.state.stars,
                        replay: replay, watchSolution: watchSolution)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .navigationTitle(level.isDaily ? "Daily Puzzle" : "\(level.world)-\(level.index) · \(level.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    // Only ask when there is progress to lose.
                    if game.isDemo { game.stopDemo() }
                    else if game.state.moveCount > 0 && !game.solved { confirmRestart = true } else { replay() }
                } label: { Image(systemName: "arrow.counterclockwise") }
                    .accessibilityLabel("Restart level")
            }
        }
        .confirmationDialog("Restart this level?", isPresented: $confirmRestart, titleVisibility: .visible) {
            Button("Restart", role: .destructive) { replay() }
        } message: {
            Text("Your \(game.state.moveCount) moves will be lost.")
        }
        .alert("No solution available", isPresented: $solutionMissing) {
            Button("OK") {}
        } message: {
            Text("A solution couldn't be worked out for this level.")
        }
        .onChange(of: game.solved) { _, solved in
            guard solved, !game.isDemo else { return }
            app.recordCompletion(level, stars: game.state.stars)
            Task {
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation(.spring(duration: 0.4)) { showWin = true }
            }
        }
    }

    private func replay() {
        withAnimation { showWin = false }
        if game.isDemo { game.stopDemo() } else { game.reset() }
    }

    /// Works out a par solution off the main thread, then plays it.
    private func watchSolution() {
        withAnimation {
            showWin = false
            findingSolution = true
        }
        let level = level
        Task {
            let moves = await Task.detached(priority: .userInitiated) { Solver.solution(for: level) }.value
            withAnimation { findingSolution = false }
            if let moves {
                withAnimation { game.playDemo(moves) }
            } else {
                solutionMissing = true
            }
        }
    }
}

// MARK: - Status

private struct StatusBar: View {
    let game: GameModel

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(game.targets.enumerated()), id: \.offset) { k, target in
                let matched = game.scores[k] >= MatchEvaluator.solvedThreshold
                if let img = MaskRenderer.image(current: game.masks[k], ghost: game.preview?.masks?[k],
                                                target: target, matched: matched,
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
                matchText
                    .font(.system(.headline, design: .rounded))
                    .monospacedDigit()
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

extension StatusBar {
    /// "62% match", or while previewing a rotation "62% → 81%" / "Can't turn here".
    @ViewBuilder fileprivate var matchText: some View {
        let now = Int((game.matchScore * 100).rounded())
        if let preview = game.preview {
            if let score = preview.score {
                let next = Int((score * 100).rounded())
                Text("\(now)% → \(next)%")
                    .foregroundStyle(next > now ? Color(uiColor: Theme.targetMatched) : next < now ? Color(uiColor: Theme.target) : Theme.ink)
            } else {
                Text("Can't turn here").foregroundStyle(Color(uiColor: Theme.target))
            }
        } else {
            Text("\(now)% match")
                .foregroundStyle(game.solved ? Color(uiColor: Theme.targetMatched) : Theme.ink)
        }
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

// MARK: - Demo

/// Replaces the controls while the game shows a solution.
private struct DemoBar: View {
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
                    Text(game.demoFinished ? "Try It Yourself" : "Stop")
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(game.demoFinished ? Theme.accent : .white.opacity(0.85), in: .capsule)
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
    @AppStorage("tips.rotatePreviewUsed") private var previewUsed = false

    var body: some View {
        // Tip = around the left-right axis, Spin = around the vertical axis, Roll = around the axis facing the wall.
        VStack(spacing: 4) {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    ForEach(["Tip", "Spin", "Roll"], id: \.self) { name in
                        Text(name)
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(Theme.ink.opacity(0.6))
                    }
                }
                GridRow {
                    RotateButton(game: game, axis: .x, positive: true, label: "Tip backward", hint: Self.tipHint) { previewUsed = true }
                    RotateButton(game: game, axis: .y, positive: true, label: "Spin left", hint: Self.spinHint) { previewUsed = true }
                    RotateButton(game: game, axis: .z, positive: true, label: "Roll left", hint: Self.rollHint) { previewUsed = true }
                }
                GridRow {
                    RotateButton(game: game, axis: .x, positive: false, label: "Tip forward", hint: Self.tipHint) { previewUsed = true }
                    RotateButton(game: game, axis: .y, positive: false, label: "Spin right", hint: Self.spinHint) { previewUsed = true }
                    RotateButton(game: game, axis: .z, positive: false, label: "Roll right", hint: Self.rollHint) { previewUsed = true }
                }
            }
            if !previewUsed {
                Text("Hold to preview")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
        }
    }

    private static let tipHint = "Turns the piece around its left-right axis"
    private static let spinHint = "Turns the piece around its vertical axis"
    private static let rollHint = "Turns the piece around the axis facing the wall"
}

/// Tap to rotate right away. Press and hold to preview the result as a ghost piece and shadow:
/// release to apply, or slide off the button to cancel.
private struct RotateButton: View {
    let game: GameModel
    let axis: ShadowCore.Axis
    let positive: Bool
    let label: String
    let hint: String
    let onPreviewed: () -> Void

    @State private var pressed = false
    @State private var inside = true
    @State private var held = false
    @State private var holdTask: Task<Void, Never>?

    private static let size: CGFloat = 46
    /// Finger can drift this far outside the button before the preview cancels.
    private static let slop: CGFloat = 20

    private var previewBlocked: Bool { held && inside && game.preview?.isBlocked == true }

    var body: some View {
        RotationGlyph(symbol: positive ? "arrow.counterclockwise" : "arrow.clockwise", axis: axis)
            .frame(width: Self.size, height: Self.size)
            .background(background, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.accent, lineWidth: held && inside ? 2 : 0))
            .foregroundStyle(Theme.ink)
            .scaleEffect(pressed && inside ? 0.93 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed && inside)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in changed(value.location) }
                    .onEnded { _ in ended() }
            )
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityHint(hint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { game.rotate(axis, positive: positive) }
    }

    private var background: Color {
        if previewBlocked { return Color(uiColor: Theme.target).opacity(0.25) }
        return .white.opacity(pressed && inside ? 0.65 : 0.85)
    }

    private func changed(_ location: CGPoint) {
        let zone = CGRect(x: 0, y: 0, width: Self.size, height: Self.size).insetBy(dx: -Self.slop, dy: -Self.slop)
        let nowInside = zone.contains(location)
        if !pressed {
            pressed = true
            inside = true
            holdTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled, pressed, inside else { return }
                held = true
                game.beginPreview(axis, positive: positive)
                onPreviewed()
            }
            return
        }
        guard nowInside != inside else { return }
        inside = nowInside
        if !held { return }
        if nowInside {
            game.beginPreview(axis, positive: positive)
        } else {
            game.cancelPreview()
        }
    }

    private func ended() {
        holdTask?.cancel()
        holdTask = nil
        defer {
            pressed = false
            inside = true
            held = false
        }
        guard inside else {
            game.cancelPreview()
            return
        }
        if held {
            game.commitPreview()
        } else {
            game.rotate(axis, positive: positive)
        }
    }
}
