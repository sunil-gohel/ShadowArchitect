import Foundation
import Observation
import ShadowCore

/// Drives one play session of a level on top of the pure `PuzzleState`.
@MainActor
@Observable
final class GameModel {
    private(set) var state: PuzzleState
    private(set) var selected = 0
    private(set) var masks: [ShadowMask]
    private(set) var scores: [Double]
    private(set) var solved = false
    /// Bumped whenever pieces, lights or selection change, so the 3D scene can resync.
    private(set) var revision = 0
    /// Bumped on blocked moves, so the scene can shake the piece.
    private(set) var blockedRevision = 0

    /// What a held rotate button would do, shown as a ghost piece and ghost shadow until released.
    struct RotationPreview {
        let move: Move
        /// Nil when the rotation is blocked (piece would leave the board or overlap another piece).
        let placements: [Placement]?
        let masks: [ShadowMask]?
        let score: Double?
        var isBlocked: Bool { placements == nil }
    }
    private(set) var preview: RotationPreview?
    /// The last move that changed the puzzle (used by the tutorial).
    private(set) var lastMove: Move?

    /// How close the shadow is: 0 = not yet, 1 = getting warmer (≥ 75%), 2 = almost there (≥ 90%).
    private(set) var closeness = 0
    /// Bumped each time `closeness` goes up, to pulse the ring.
    private(set) var closenessRevision = 0
    static let warmThreshold = 0.75
    static let closeThreshold = 0.90

    /// True while the camera is away from the level's default view (reported by the scene).
    var cameraMoved = false
    /// Bumped to ask the scene to return the camera to its default view.
    private(set) var cameraResetRevision = 0

    func resetCamera() {
        cameraResetRevision += 1
    }

    /// True while (and after) the game plays a solution by itself. Demo solves don't count.
    private(set) var isDemo = false
    private(set) var demoFinished = false
    private(set) var demoLength = 0
    @ObservationIgnored private var demoTask: Task<Void, Never>?
    /// Bumped whenever `preview` changes, so the 3D scene can resync.
    private(set) var previewRevision = 0

    var level: Level { state.level }
    var targets: [ShadowMask] { state.targets }
    var pieceCount: Int { level.shapes.count }
    var showsDepthControls: Bool { level.shadowAxes.contains(.z) }
    var matchScore: Double { scores.min() ?? 0 }

    init(level: Level) {
        let s = PuzzleState(level: level)
        state = s
        masks = s.currentMasks()
        scores = s.matchScores()
        Feedback.shared.world = level.world
    }

    func select(_ piece: Int) {
        guard !solved, piece != selected, (0..<pieceCount).contains(piece) else { return }
        selected = piece
        revision += 1
        Feedback.shared.play(.select)
    }

    func selectNext() {
        select((selected + 1) % pieceCount)
    }

    func translate(_ dx: Int, _ dy: Int, _ dz: Int) {
        perform(.translate(piece: selected, by: Int3(dx, dy, dz)), sound: .move)
    }

    func rotate(_ axis: Axis, positive: Bool) {
        perform(.rotate(piece: selected, axis: axis, positive: positive), sound: .rotate)
    }

    func beginPreview(_ axis: Axis, positive: Bool) {
        preview(.rotate(piece: selected, axis: axis, positive: positive))
    }

    /// Shows any move as a ghost without applying it (rotation preview and hints).
    /// Selects the move's piece first so the ghost appears on it.
    func preview(_ move: Move) {
        guard !solved else { return }
        if let piece = move.piece, piece != selected { select(piece) }
        if let r = state.result(of: move), r.placements != state.placements || r.lightPresets != state.lightPresets {
            let masks = PuzzleState.masks(level: level, placements: r.placements, lightPresets: r.lightPresets)
            let score = zip(masks, state.targets).map { MatchEvaluator.iou($0, $1) }.min() ?? 0
            preview = RotationPreview(move: move, placements: r.placements, masks: masks, score: score)
        } else {
            preview = RotationPreview(move: move, placements: nil, masks: nil, score: nil)
        }
        previewRevision += 1
        Feedback.shared.play(.select)
    }

    func cancelPreview() {
        guard preview != nil else { return }
        preview = nil
        previewRevision += 1
    }

    /// Applies the previewed rotation (or shakes the piece if it is blocked).
    func commitPreview() {
        guard let p = preview else { return }
        cancelPreview()
        perform(p.move, sound: .rotate)
    }

    /// Restarts the level and plays `moves` one by one, selecting each move's piece first.
    func playDemo(_ moves: [Move]) {
        demoTask?.cancel()
        reset()
        isDemo = true
        demoFinished = false
        demoLength = moves.count
        demoTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            for move in moves {
                guard let self, !Task.isCancelled else { return }
                if let piece = move.piece, piece != self.selected {
                    self.select(piece)
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                }
                self.perform(move, sound: Self.sound(for: move))
                try? await Task.sleep(for: .milliseconds(650))
            }
            self?.demoFinished = true
        }
    }

    /// Stops a demo and puts the level back to its start for the player.
    func stopDemo() {
        demoTask?.cancel()
        demoTask = nil
        isDemo = false
        demoFinished = false
        reset()
    }

    private static func sound(for move: Move) -> Feedback.Sound {
        switch move {
        case .translate: .move
        case .rotate: .rotate
        case .cycleLight: .light
        }
    }

    func cycleLight(_ index: Int) {
        perform(.cycleLight(light: index), sound: .light)
    }

    func undo() {
        guard !solved, state.undo() else { return }
        refresh()
        Feedback.shared.play(.move)
    }

    func reset() {
        state.reset()
        solved = false
        selected = 0
        refresh()
    }

    private func perform(_ move: Move, sound: Feedback.Sound) {
        guard !solved else { return }
        if state.apply(move) {
            lastMove = move
            let before = closeness
            refresh()
            if state.isSolved {
                solved = true
                Feedback.shared.play(.solved)
            } else if closeness > before {
                closenessRevision += 1
                Feedback.shared.play(.near)
            } else {
                Feedback.shared.play(sound)
            }
        } else {
            blockedRevision += 1
            Feedback.shared.play(.blocked)
        }
    }

    private func refresh() {
        cancelPreview()
        masks = state.currentMasks()
        scores = zip(masks, state.targets).map { MatchEvaluator.iou($0, $1) }
        let score = matchScore
        closeness = score >= Self.closeThreshold ? 2 : score >= Self.warmThreshold ? 1 : 0
        revision += 1
    }
}
