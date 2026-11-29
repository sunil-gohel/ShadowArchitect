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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(TutorialStep.doneKey) private var tutorialDone = false
    @State private var tutorialStep: TutorialStep?
    @State private var hint: HintCard.Content?
    @State private var hintMoves: [Move] = []

    init(level: Level) {
        self.level = level
        _game = State(initialValue: GameModel(level: level))
        _hintVisible = State(initialValue: level.hint != nil)
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// iPad and other wide windows: controls in a side column instead of over the scene.
    private var usesSidePanel: Bool { horizontalSizeClass == .regular }

    var body: some View {
        ZStack {
            if usesSidePanel {
                HStack(spacing: 0) {
                    scene
                        .overlay(alignment: .topTrailing) { resetViewButton.padding(12) }
                    hud
                        .padding(.top, 12)
                        .frame(width: 380)
                        .background(Theme.paper.ignoresSafeArea())
                }
            } else {
                scene
                hud.frame(maxWidth: 640)
            }

            if showWin {
                Color.black.opacity(0.25).ignoresSafeArea()
                CenteredScrollView {
                    WinView(level: level, moves: game.state.moveCount, stars: game.state.stars,
                            shadows: winShadows, replay: replay, watchSolution: watchSolution)
                }
                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                if !reduceMotion {
                    ConfettiView().ignoresSafeArea()
                }
            }
        }
        .overlayPreferenceValue(TutorialAnchorKey.self) { anchors in
            if let step = tutorialStep, !showWin, !game.isDemo {
                TutorialOverlay(step: step, anchors: anchors, next: advanceTutorial, skip: finishTutorial)
                    .transition(.opacity)
            }
        }
        .onAppear {
            // First time only (not for players who already solved 1-1), or when asked for in Settings.
            let firstTime = !tutorialDone && !app.completedIDs.contains(level.id)
            if level.id == TutorialStep.levelID && tutorialStep == nil && (firstTime || app.tutorialRequested) {
                app.tutorialRequested = false
                hintVisible = false
                tutorialStep = .target
            }
        }
        .onChange(of: game.state.moveCount) { old, new in
            // Move and rotate steps finish once the player tries that control.
            guard new > old, let step = tutorialStep, step.waitsForAction, let move = game.lastMove else { return }
            let matches: Bool = switch (step, move) {
            case (.move, .translate), (.rotate, .rotate): true
            default: false
            }
            guard matches else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                if tutorialStep == step { advanceTutorial() }
            }
        }
        .onChange(of: game.state.moveCount) { old, new in
            // A hint is worked out for one position; any move makes it stale.
            if hint != nil { closeHint() }
            // Lifetime move counter for the stats screen (undo, restart and demos don't count).
            if new > old && !game.isDemo { app.recordMove() }
        }
        .onChange(of: game.closenessRevision) {
            // VoiceOver users don't see the glow or may have haptics off.
            AccessibilityNotification.Announcement(game.closeness == 2 ? String(localized: "Almost there") : String(localized: "Getting warmer")).post()
        }
        .onChange(of: tutorialStep) { _, step in
            if let step {
                AccessibilityNotification.Announcement("\(step.title). \(step.message)").post()
            }
        }
        .navigationTitle(level.isDaily ? String(localized: "Daily Puzzle") : "\(level.world)-\(level.index) · \(level.name)")
        .navigationBarTitleDisplayMode(.inline)
        .focusedSceneValue(\.gameActions, gameActions)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: requestHint) { Image(systemName: "lightbulb") }
                    .disabled(game.solved || game.isDemo || hint != nil)
                    .accessibilityLabel("Hint")
            }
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
            if tutorialStep != nil { finishTutorial() }
            app.recordCompletion(level, stars: game.state.stars)
            Task {
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.4)) { showWin = true }
            }
        }
    }

    /// The player's final shadow inside the target outline, one image per wall, for the win screen.
    private var winShadows: [CGImage] {
        game.targets.indices.compactMap { k in
            MaskRenderer.image(current: game.masks[k], target: game.targets[k], matched: true,
                               mirrored: level.lights[k].wall == .left, pixelsPerSample: 6,
                               background: Theme.wall, crop: true, dark: colorScheme == .dark)
        }
    }

    // MARK: Layout pieces

    private var scene: some View {
        GameSceneView(model: game, revision: game.revision, blockedRevision: game.blockedRevision,
                      previewRevision: game.previewRevision, cameraResetRevision: game.cameraResetRevision)
            .ignoresSafeArea()
    }

    /// Status, hints and controls: over the scene on iPhone, in the side column on iPad.
    private var hud: some View {
        VStack(spacing: 10) {
            StatusBar(game: game)
            if let hint {
                HintCard(content: hint, nextHint: showNextMoveHint, watchSolution: watchSolution, close: closeHint)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            } else if hintVisible, let hint = level.displayHint {
                HintBanner(text: hint) { withAnimation { hintVisible = false } }
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
            if !usesSidePanel {
                HStack {
                    Spacer()
                    resetViewButton
                }
            }
            Spacer()
            if game.isDemo || findingSolution {
                DemoBar(game: game, finding: findingSolution)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            } else {
                ControlPanel(game: game)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var resetViewButton: some View {
        if game.cameraMoved && !game.isDemo {
            Button {
                game.resetCamera()
            } label: {
                Label("Reset View", systemImage: "camera.rotate")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(minHeight: 36)
                    .background(.ultraThinMaterial, in: .capsule)
            }
            .foregroundStyle(Theme.ink)
            .accessibilityLabel("Reset camera view")
            .transition(.opacity)
        }
    }

    // MARK: Hints

    private func requestHint() {
        withAnimation {
            hintVisible = false
            hint = .loading
        }
        let level = level
        let placements = game.state.placements
        let presets = game.state.lightPresets
        Task {
            let moves = await Task.detached(priority: .userInitiated) {
                Solver.solution(for: level, placements: placements, lightPresets: presets)
            }.value
            guard case .loading? = hint else { return } // closed or moved meanwhile
            withAnimation {
                if let moves, let first = moves.first {
                    hintMoves = moves
                    hint = .hint(step: 1, text: HintText.general(first, pieceCount: game.pieceCount, remaining: moves.count))
                } else {
                    hint = .unavailable
                }
            }
        }
    }

    private func showNextMoveHint() {
        guard let first = hintMoves.first else { return }
        withAnimation { hint = .hint(step: 2, text: HintText.exact(first, pieceCount: game.pieceCount)) }
        game.preview(first)
    }

    private func closeHint() {
        withAnimation { hint = nil }
        hintMoves = []
        game.cancelPreview()
    }

    private func advanceTutorial() {
        withAnimation(.easeInOut(duration: 0.2)) {
            if let next = tutorialStep?.next { tutorialStep = next } else { finishTutorial() }
        }
    }

    private func finishTutorial() {
        withAnimation(.easeInOut(duration: 0.2)) { tutorialStep = nil }
        tutorialDone = true
        app.pushToCloud()
    }

    /// Actions for the Puzzle menu and keyboard shortcuts.
    private var gameActions: GameActions {
        GameActions(
            canPlay: !game.solved && !game.isDemo && !showWin,
            canUndo: game.state.canUndo && !game.solved && !game.isDemo,
            hasDepth: game.showsDepthControls,
            hasSun: level.lights.contains(where: \.isAdjustable),
            pieceCount: game.pieceCount,
            move: { [game] dx, dy, dz in game.translate(dx, dy, dz) },
            rotate: { [game] axis, positive in game.rotate(axis, positive: positive) },
            cycleSun: { [game, level] in
                if let k = level.lights.firstIndex(where: \.isAdjustable) { game.cycleLight(k) }
            },
            selectPiece: { [game] i in game.select(i) },
            nextPiece: { [game] in game.selectNext() },
            undo: { [game] in game.undo() },
            restart: {
                if game.isDemo { game.stopDemo() }
                else if game.state.moveCount > 0 && !game.solved { confirmRestart = true } else { replay() }
            },
            hint: { if hint == nil { requestHint() } }
        )
    }

    private func replay() {
        withAnimation { showWin = false }
        if game.isDemo { game.stopDemo() } else { game.reset() }
    }

    /// Works out a par solution off the main thread, then plays it.
    private func watchSolution() {
        closeHint()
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
    @ViewBuilder fileprivate var detailText: some View {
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
private struct ProgressRing: View {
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
                .foregroundStyle(Theme.secondaryText)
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

// MARK: - Controls

private struct ControlPanel: View {
    let game: GameModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var dotScaled: CGFloat = 26
    private var dot: CGFloat { min(dotScaled, 36) }
    @ScaledMetric(relativeTo: .body) private var padScaled: CGFloat = PadMetrics.base
    @State private var panelWidth: CGFloat = 0

    /// Width the move and rotate pads need side by side (3 buttons each, plus depth buttons).
    private var sideBySideWidth: CGFloat {
        let s = PadMetrics.clamp(padScaled)
        let move = 3 * s + 8 + (game.showsDepthControls ? s + 8 : 0)
        let rotate = 3 * s + 8
        return move + 12 + rotate
    }
    private var stacked: Bool { panelWidth > 0 && panelWidth < sideBySideWidth }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                    if game.pieceCount > 1 {
                        ForEach(0..<game.pieceCount, id: \.self) { i in
                            Button { game.select(i) } label: {
                                Circle()
                                    .fill(Color(uiColor: Theme.pieceColors[i % Theme.pieceColors.count]))
                                    .frame(width: dot, height: dot)
                                    .overlay(Circle().stroke(.white, lineWidth: game.selected == i ? 3 : 0))
                                    .shadow(color: .black.opacity(game.selected == i ? 0.3 : 0), radius: 3)
                                    .frame(width: max(44, dot + 12), height: max(44, dot + 12))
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
                                    .labelStyle(CompactLabelStyle(iconOnly: typeSize.isAccessibilitySize))
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(Color.yellow.opacity(0.35), in: .capsule)
                            }
                            .foregroundStyle(Theme.ink)
                            .accessibilityLabel("Change light angle")
                        }
                    }
                    Button { game.undo() } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .labelStyle(CompactLabelStyle(iconOnly: typeSize.isAccessibilitySize))
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Theme.surface.opacity(0.85), in: .capsule)
                    }
                    .foregroundStyle(Theme.ink)
                    .disabled(!game.state.canUndo)
                    .opacity(game.state.canUndo ? 1 : 0.45)
                    .buttonRepeatBehavior(.enabled)
                    .accessibilityLabel("Undo")
            }

            // Side by side when there's room; stacked with large text or narrow screens.
            let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            layout {
                MovePad(game: game).tutorialAnchor(.movePad)
                if !stacked { Spacer(minLength: 0) }
                RotatePad(game: game).tutorialAnchor(.rotatePad)
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { panelWidth = $0 }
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
    let label: LocalizedStringKey
    var text: LocalizedStringKey?
    var axis: ShadowCore.Axis?
    var hint: LocalizedStringKey?
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = PadMetrics.base
    private var size: CGFloat { PadMetrics.clamp(scaled) }

    var body: some View {
        Button(action: action) {
            Group {
                if let text {
                    Text(text)
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 2)
                } else if let axis {
                    RotationGlyph(symbol: symbol, axis: axis, size: size)
                } else {
                    Image(systemName: symbol).font(.system(size: size * 0.39, weight: .semibold))
                }
            }
            .frame(width: size, height: size)
            .background(Theme.surface.opacity(0.85), in: .rect(cornerRadius: 12))
            .foregroundStyle(Theme.ink)
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
    }
}

/// Pad button size: grows with Dynamic Type, capped so both pads still fit on a phone.
enum PadMetrics {
    static let base: CGFloat = 46
    static func clamp(_ scaled: CGFloat) -> CGFloat { min(max(scaled, base), 62) }
}

/// Text and icon normally; icon only when space is tight (VoiceOver still reads the title).
struct CompactLabelStyle: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            configuration.icon
        } else {
            HStack(spacing: 6) {
                configuration.icon
                configuration.title
            }
        }
    }
}

/// A rotation arrow drawn around its axis, as seen from the front:
/// Tip turns around a left–right axis, Spin around a vertical axis, Roll around the axis pointing at you.
private struct RotationGlyph: View {
    let symbol: String
    let axis: ShadowCore.Axis
    var size: CGFloat = PadMetrics.base

    var body: some View {
        let glyph = size * 0.65
        ZStack {
            switch axis {
            case .x:
                Capsule().fill(Theme.accent).frame(width: glyph, height: 2.5)
            case .y:
                Capsule().fill(Theme.accent).frame(width: 2.5, height: glyph)
            case .z:
                Circle().fill(Theme.accent).frame(width: 6, height: 6)
            }
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .semibold))
                .scaleEffect(x: axis == .x ? 0.5 : 1, y: axis == .y ? 0.5 : 1)
        }
        .frame(width: glyph, height: glyph)
    }
}

private struct MovePad: View {
    let game: GameModel
    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = PadMetrics.base
    private var size: CGFloat { PadMetrics.clamp(scaled) }

    var body: some View {
        HStack(spacing: 8) {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    Color.clear.frame(width: size, height: size)
                    PadButton(symbol: "arrow.up", label: "Move up") { game.translate(0, 1, 0) }
                    Color.clear.frame(width: size, height: size)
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
                    ForEach(Array([LocalizedStringKey("Tip"), LocalizedStringKey("Spin"), LocalizedStringKey("Roll")].enumerated()), id: \.offset) { _, name in
                        Text(name)
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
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
                    .foregroundStyle(Theme.accentText)
                    .accessibilityHidden(true)
            }
        }
    }

    private static var tipHint: LocalizedStringKey { "Turns the piece around its left-right axis" }
    private static var spinHint: LocalizedStringKey { "Turns the piece around its vertical axis" }
    private static var rollHint: LocalizedStringKey { "Turns the piece around the axis facing the wall" }
}

/// Tap to rotate right away. Press and hold to preview the result as a ghost piece and shadow:
/// release to apply, or slide off the button to cancel.
private struct RotateButton: View {
    let game: GameModel
    let axis: ShadowCore.Axis
    let positive: Bool
    let label: LocalizedStringKey
    let hint: LocalizedStringKey
    let onPreviewed: () -> Void

    @State private var pressed = false
    @State private var inside = true
    @State private var held = false
    @State private var holdTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = PadMetrics.base
    private var size: CGFloat { PadMetrics.clamp(scaled) }
    /// Finger can drift this far outside the button before the preview cancels.
    private static let slop: CGFloat = 20

    private var previewBlocked: Bool { held && inside && game.preview?.isBlocked == true }

    var body: some View {
        RotationGlyph(symbol: positive ? "arrow.counterclockwise" : "arrow.clockwise", axis: axis, size: size)
            .frame(width: size, height: size)
            .background(background, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.accent, lineWidth: held && inside ? 2 : 0))
            .foregroundStyle(Theme.ink)
            .scaleEffect(pressed && inside && !reduceMotion ? 0.93 : 1)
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
        return Theme.surface.opacity(pressed && inside ? 0.65 : 0.85)
    }

    private func changed(_ location: CGPoint) {
        let zone = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: -Self.slop, dy: -Self.slop)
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
