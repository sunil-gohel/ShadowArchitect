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
            refresh()
            if state.isSolved {
                solved = true
                Feedback.shared.play(.solved)
            } else {
                Feedback.shared.play(sound)
            }
        } else {
            blockedRevision += 1
            Feedback.shared.play(.blocked)
        }
    }

    private func refresh() {
        masks = state.currentMasks()
        scores = zip(masks, state.targets).map { MatchEvaluator.iou($0, $1) }
        revision += 1
    }
}
