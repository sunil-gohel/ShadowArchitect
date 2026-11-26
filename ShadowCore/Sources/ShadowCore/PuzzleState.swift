import Foundation

public enum Move: Hashable, Sendable {
    case translate(piece: Int, by: Int3)
    case rotate(piece: Int, axis: Axis, positive: Bool)
    case cycleLight(light: Int)

    public static func allMoves(pieceCount: Int, lights: [LightSpec]) -> [Move] {
        var moves: [Move] = []
        let steps = [Int3(1, 0, 0), Int3(-1, 0, 0), Int3(0, 1, 0), Int3(0, -1, 0), Int3(0, 0, 1), Int3(0, 0, -1)]
        for p in 0..<pieceCount {
            for s in steps { moves.append(.translate(piece: p, by: s)) }
            for a in Axis.allCases {
                moves.append(.rotate(piece: p, axis: a, positive: true))
                moves.append(.rotate(piece: p, axis: a, positive: false))
            }
        }
        for (i, l) in lights.enumerated() where l.isAdjustable {
            moves.append(.cycleLight(light: i))
        }
        return moves
    }
}

/// The full, platform-independent state of a puzzle being played.
public struct PuzzleState: Sendable {
    public let level: Level
    public let targets: [ShadowMask]
    public private(set) var placements: [Placement]
    public private(set) var lightPresets: [Int]
    public private(set) var moveCount: Int = 0

    private struct Snapshot: Sendable {
        let placements: [Placement]
        let lightPresets: [Int]
    }
    private var history: [Snapshot] = []

    public init(level: Level) {
        self.level = level
        self.targets = level.targetMasks()
        self.placements = level.start
        self.lightPresets = level.lights.map(\.start)
    }

    public var canUndo: Bool { !history.isEmpty }

    public func cells(ofPiece i: Int) -> [Int3] {
        level.shapes[i].worldCells(placements[i])
    }

    public func lightDirection(_ i: Int) -> Vec3 {
        level.lights[i].presets[lightPresets[i]]
    }

    /// Result of trying a move, without changing state.
    public func result(of move: Move) -> (placements: [Placement], lightPresets: [Int])? {
        PuzzleState.result(level: level, placements: placements, lightPresets: lightPresets, move: move)
    }

    /// Applies a move. Returns false (and changes nothing) when it is blocked.
    @discardableResult
    public mutating func apply(_ move: Move) -> Bool {
        guard let r = result(of: move) else { return false }
        if r.placements == placements && r.lightPresets == lightPresets { return false }
        history.append(Snapshot(placements: placements, lightPresets: lightPresets))
        placements = r.placements
        lightPresets = r.lightPresets
        moveCount += 1
        return true
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let last = history.popLast() else { return false }
        placements = last.placements
        lightPresets = last.lightPresets
        moveCount = max(0, moveCount - 1)
        return true
    }

    public mutating func reset() {
        placements = level.start
        lightPresets = level.lights.map(\.start)
        moveCount = 0
        history.removeAll()
    }

    public func currentMasks() -> [ShadowMask] {
        PuzzleState.masks(level: level, placements: placements, lightPresets: lightPresets)
    }

    public func matchScores() -> [Double] {
        zip(currentMasks(), targets).map { MatchEvaluator.iou($0, $1) }
    }

    /// The weakest wall's match; the puzzle is solved when every wall matches.
    public var matchScore: Double { matchScores().min() ?? 0 }

    public var isSolved: Bool { matchScore >= MatchEvaluator.solvedThreshold }

    public var stars: Int { StarRating.stars(moves: moveCount, par: level.par) }

    // MARK: - Static helpers (shared with the level generator)

    public static func result(level: Level, placements: [Placement], lightPresets: [Int], move: Move)
        -> (placements: [Placement], lightPresets: [Int])? {
        var pl = placements
        var lp = lightPresets
        switch move {
        case let .translate(piece, by):
            pl[piece].position = pl[piece].position + by
        case let .rotate(piece, axis, positive):
            let shape = level.shapes[piece]
            let old = pl[piece]
            let newO = old.orientation.then(.quarterTurn(axis, positive: positive))
            let oldExt = shape.extent(old.orientation)
            let newExt = shape.extent(newO)
            // Keep the bounding box roughly centered where it was, then clamp into the board.
            var pos = old.position + Int3((oldExt.x - newExt.x) / 2, (oldExt.y - newExt.y) / 2, (oldExt.z - newExt.z) / 2)
            let s = level.board.size
            pos.x = min(max(pos.x, 0), s.x - newExt.x)
            pos.y = min(max(pos.y, 0), s.y - newExt.y)
            pos.z = min(max(pos.z, 0), s.z - newExt.z)
            pl[piece] = Placement(orientation: newO, position: pos)
        case let .cycleLight(light):
            guard level.lights[light].isAdjustable else { return nil }
            lp[light] = (lp[light] + 1) % level.lights[light].presets.count
        }
        return isValid(level: level, placements: pl) ? (pl, lp) : nil
    }

    public static func isValid(level: Level, placements: [Placement]) -> Bool {
        var occupied = Set<Int3>()
        for (shape, p) in zip(level.shapes, placements) {
            for c in shape.worldCells(p) {
                guard level.board.contains(c), occupied.insert(c).inserted else { return false }
            }
        }
        return true
    }

    public static func masks(level: Level, placements: [Placement], lightPresets: [Int]) -> [ShadowMask] {
        let cells = zip(level.shapes, placements).flatMap { $0.worldCells($1) }
        return level.lights.enumerated().map { i, l in
            ShadowProjector.project(cells: cells, direction: l.presets[lightPresets[i]], wall: l.wall, board: level.board)
        }
    }
}

public enum StarRating {
    public static func stars(moves: Int, par: Int) -> Int {
        if moves <= par { return 3 }
        if moves <= par + max(3, par / 2) { return 2 }
        return 1
    }
}

/// Progression and paywall rules.
public enum UnlockPolicy {
    /// Levels 1...freeLevelCount are free; the rest need the Full Game purchase.
    public static let freeLevelCount = 20

    public enum State: Equatable, Sendable {
        case unlocked
        case needsPrevious
        case needsPurchase
    }

    public static func state(of level: Level, completed: Set<String>, ordered: [Level], purchased: Bool) -> State {
        if level.number > freeLevelCount && !purchased { return .needsPurchase }
        if level.number == 1 || completed.contains(level.id) { return .unlocked }
        guard let prev = ordered.first(where: { $0.number == level.number - 1 }) else { return .unlocked }
        return completed.contains(prev.id) ? .unlocked : .needsPrevious
    }
}
