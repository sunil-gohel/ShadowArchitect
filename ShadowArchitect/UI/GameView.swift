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
        .navigationTitle(navigationTitle)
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

    private var navigationTitle: String {
        if level.isDaily { return String(localized: "Daily Puzzle") }
        if let d = level.endlessDifficulty { return String(localized: "Endless · \(d.title)") }
        return "\(level.world)-\(level.index) · \(level.name)"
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
