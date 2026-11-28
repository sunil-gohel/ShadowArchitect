import Foundation

/// Finds a move-by-move solution for a level, using the same method the level generator
/// uses to compute par, so the result is at most `level.par` moves long.
///
/// - Single piece: exact shortest path (breadth-first search).
/// - Several pieces: places pieces one at a time in the best order, then turns the suns.
public enum Solver {
    /// Moves that can change a shadow: steps along an axis no wall projects away, every rotation,
    /// and every adjustable sun.
    public static func shadowRelevantMoves(for level: Level) -> [Move] {
        let axes = level.shadowAxes
        return Move.allMoves(pieceCount: level.shapes.count, lights: level.lights).filter {
            if case let .translate(_, by) = $0 {
                return (by.x != 0 && axes.contains(.x)) || (by.y != 0 && axes.contains(.y)) || (by.z != 0 && axes.contains(.z))
            }
            return true
        }
    }

    /// A solution from the level's start, or nil if none is found within the search limits.
    public static func solution(for level: Level) -> [Move]? {
        solution(for: level, placements: level.start, lightPresets: level.lights.map(\.start))
    }

    /// A solution from any position of the level (used for hints mid-game).
    public static func solution(for level: Level, placements: [Placement], lightPresets: [Int]) -> [Move]? {
        let start = Node(placements: placements, presets: lightPresets)
        let targets = level.targetMasks()
        let moves = shadowRelevantMoves(for: level)
        let pieces = level.shapes.count

        if pieces == 1 {
            return search(level: level, from: start, moves: moves, maxStates: 200_000) { node in
                let masks = PuzzleState.masks(level: level, placements: node.placements, lightPresets: node.presets)
                return zip(masks, targets).allSatisfy { MatchEvaluator.iou($0, $1) >= MatchEvaluator.solvedThreshold }
            }?.moves
        }

        var best: [Move]?
        for order in permutations(Array(0..<pieces)) {
            var current = start
            var path: [Move] = []
            var ok = true
            for p in order {
                let target = Set(level.shapes[p].worldCells(level.solution[p]))
                let pieceMoves = moves.filter {
                    switch $0 {
                    case let .translate(piece, _), let .rotate(piece, _, _): piece == p
                    case .cycleLight: false
                    }
                }
                guard let found = search(level: level, from: current, moves: pieceMoves, maxStates: 60_000, goal: {
                    Set(level.shapes[p].worldCells($0.placements[p])) == target
                }) else { ok = false; break }
                path += found.moves
                current = found.end
            }
            guard ok else { continue }
            for (k, light) in level.lights.enumerated() where light.isAdjustable {
                let n = light.presets.count
                path += Array(repeating: .cycleLight(light: k), count: (light.solution - current.presets[k] + n) % n)
            }
            if best == nil || path.count < best!.count { best = path }
        }
        if let best { return best }

        // Pieces can block each other's spots so no one-at-a-time order works (this happens
        // mid-game). Fall back to searching all pieces' moves together for any matching shadow.
        return search(level: level, from: start, moves: moves, maxStates: 400_000) { node in
            let masks = PuzzleState.masks(level: level, placements: node.placements, lightPresets: node.presets)
            return zip(masks, targets).allSatisfy { MatchEvaluator.iou($0, $1) >= MatchEvaluator.solvedThreshold }
        }?.moves
    }

    // MARK: - Search

    struct Node: Hashable {
        var placements: [Placement]
        var presets: [Int]
    }

    /// Breadth-first search that remembers how each state was reached, so the path can be rebuilt.
    static func search(level: Level, from start: Node, moves: [Move], maxStates: Int,
                       goal: (Node) -> Bool) -> (moves: [Move], end: Node)? {
        if goal(start) { return ([], start) }
        var parent: [Node: (from: Node, move: Move)] = [:]
        var seen: Set<Node> = [start]
        var frontier = [start]
        while !frontier.isEmpty && seen.count < maxStates {
            var next: [Node] = []
            for node in frontier {
                for move in moves {
                    guard let r = PuzzleState.result(level: level, placements: node.placements,
                                                     lightPresets: node.presets, move: move) else { continue }
                    let child = Node(placements: r.placements, presets: r.lightPresets)
                    guard seen.insert(child).inserted else { continue }
                    parent[child] = (node, move)
                    if goal(child) { return (path(to: child, parent: parent), child) }
                    next.append(child)
                }
            }
            frontier = next
        }
        return nil
    }

    private static func path(to end: Node, parent: [Node: (from: Node, move: Move)]) -> [Move] {
        var moves: [Move] = []
        var node = end
        while let step = parent[node] {
            moves.append(step.move)
            node = step.from
        }
        return moves.reversed()
    }

    private static func permutations(_ items: [Int]) -> [[Int]] {
        guard items.count > 1 else { return [items] }
        return items.indices.flatMap { i -> [[Int]] in
            var rest = items
            let head = rest.remove(at: i)
            return permutations(rest).map { [head] + $0 }
        }
    }
}

extension Move {
    /// The piece this move acts on, or nil for a sun change.
    public var piece: Int? {
        switch self {
        case let .translate(piece, _), let .rotate(piece, _, _): piece
        case .cycleLight: nil
        }
    }
}
