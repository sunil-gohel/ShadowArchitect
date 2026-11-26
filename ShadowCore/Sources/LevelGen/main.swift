// Generates the bundled level pack deterministically.
// Usage: swift run -c release LevelGen <output levels.json>
import Foundation
import ShadowCore

// MARK: - Deterministic RNG

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Polycube library

func S(_ c: [(Int, Int, Int)]) -> Polycube { Polycube(c.map { Int3($0.0, $0.1, $0.2) }) }

let tiny: [Polycube] = [
    S([(0, 0, 0), (1, 0, 0), (0, 1, 0)]),                       // L3
    S([(0, 0, 0), (1, 0, 0), (2, 0, 0)]),                       // I3
]
let flat4: [Polycube] = [
    S([(0, 0, 0), (1, 0, 0), (2, 0, 0), (0, 1, 0)]),            // L4
    S([(0, 0, 0), (1, 0, 0), (2, 0, 0), (1, 1, 0)]),            // T4
    S([(0, 0, 0), (1, 0, 0), (1, 1, 0), (2, 1, 0)]),            // S4
]
let flat5: [Polycube] = [
    S([(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 2, 0)]), // P5
    S([(0, 0, 0), (2, 0, 0), (0, 1, 0), (1, 1, 0), (2, 1, 0)]), // U5
    S([(1, 0, 0), (0, 1, 0), (1, 1, 0), (2, 1, 0), (1, 2, 0)]), // plus
    S([(0, 0, 0), (1, 0, 0), (2, 0, 0), (3, 0, 0), (0, 1, 0)]), // L5
    S([(0, 0, 0), (1, 0, 0), (1, 1, 0), (2, 1, 0), (2, 2, 0)]), // W5
    S([(1, 0, 0), (1, 1, 0), (0, 2, 0), (1, 2, 0), (2, 2, 0)]), // T5
]
let solid4: [Polycube] = [
    S([(0, 0, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)]),            // tripod
    S([(0, 0, 0), (1, 0, 0), (1, 1, 0), (1, 1, 1)]),            // right screw
    S([(0, 0, 0), (1, 0, 0), (0, 1, 0), (0, 1, 1)]),            // left screw
]
let solid5: [Polycube] = [
    S([(0, 0, 0), (1, 0, 0), (2, 0, 0), (0, 1, 0), (0, 0, 1)]), // corner L
    S([(0, 0, 0), (1, 0, 0), (1, 1, 0), (1, 2, 0), (1, 2, 1)]), // hook
    S([(0, 0, 0), (1, 0, 0), (2, 0, 0), (1, 1, 0), (1, 0, 1)]), // T-tower
    S([(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1)]), // chair
    S([(0, 0, 0), (0, 1, 0), (0, 2, 0), (1, 2, 0), (1, 2, 1)]), // crank
]

// MARK: - World configuration

struct Config {
    var board: Int3
    var pools: [[Polycube]]          // one pool per piece
    var lights: [LightSpec]
    var scramble: Int
    var minPar: Int
}

let straightBack = LightSpec(wall: .back, presets: [Vec3(0, 0, -1)])
let sweepBack = LightSpec(wall: .back, presets: [Vec3(-0.5, 0, -1), Vec3(0, 0, -1), Vec3(0.5, 0, -1)])
let straightLeft = LightSpec(wall: .left, presets: [Vec3(-1, 0, 0)])

func config(world: Int, index i: Int) -> Config {
    switch world {
    case 1:
        let pool: [Polycube]
        switch i {
        case 1...3: pool = tiny + [flat4[0]]
        case 4...7: pool = flat4
        case 8...10: pool = flat5
        case 11...13: pool = solid4
        default: pool = solid5
        }
        return Config(board: Int3(5, 5, 3), pools: [pool], lights: [straightBack],
                      scramble: 4 + (i - 1) / 4, minPar: 2 + (i - 1) / 4)
    case 2:
        let n = i <= 10 ? 2 : 3
        let pool: [Polycube] = i <= 5 ? flat4 + tiny : (i <= 10 ? flat4 + solid4 : tiny + solid4 + flat4)
        return Config(board: Int3(7, 5, 3), pools: Array(repeating: pool, count: n), lights: [straightBack],
                      scramble: 6 + i / 3, minPar: 3 + i / 3)
    case 3:
        let n = i <= 8 ? 1 : 2
        let pool: [Polycube] = i <= 4 ? flat4 : (i <= 8 ? solid4 + flat5 : flat4 + solid4)
        return Config(board: Int3(6, 5, 4), pools: Array(repeating: pool, count: n), lights: [sweepBack],
                      scramble: 5 + i / 3, minPar: 3 + i / 4)
    default:
        let n = i <= 8 ? 1 : 2
        let pool: [Polycube] = i <= 4 ? solid4 : (i <= 8 ? solid5 : solid4 + tiny)
        return Config(board: Int3(5, 5, 5), pools: Array(repeating: pool, count: n), lights: [straightBack, straightLeft],
                      scramble: 5 + i / 3, minPar: 3 + i / 4)
    }
}

let hints: [String: String] = [
    "1-1": "Tap the piece, then use the arrows to slide it until its shadow fills the outline on the wall.",
    "1-2": "Use the rotate buttons to turn the piece. Only the shadow has to match.",
    "1-3": "Solve in fewer moves to earn three stars. Undo takes a move back.",
    "1-11": "Solid pieces cast different shadows depending on how they face the light.",
    "2-1": "Two pieces now. Tap a piece to select it, and build the shape together.",
    "3-1": "Tap the sun to change the light's angle. Now distance from the wall shifts the shadow.",
    "4-1": "Two lights, two walls. Both shadows must match at the same time.",
]

let adjectives = ["Quiet", "Amber", "Hollow", "Silver", "Folded", "Distant", "Gentle", "Hidden", "Paper", "Velvet",
                  "Crooked", "Sleeping", "Lantern", "Coral", "Misty", "Golden", "Woven", "Patient", "Lost", "Bright"]
let nouns = ["Arch", "Steps", "Harbor", "Window", "Bridge", "Tower", "Garden", "Gate", "Lantern", "Comet",
             "Orchard", "Canyon", "Echo", "Hearth", "Kite", "Meadow", "Spire", "River", "Anchor", "Loom"]

// MARK: - Helpers

func connected(_ m: ShadowMask) -> Bool {
    guard let start = m.bits.firstIndex(of: true) else { return false }
    var seen = Set([start])
    var stack = [start]
    while let k = stack.popLast() {
        let i = k % m.width, j = k / m.width
        for (di, dj) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let ni = i + di, nj = j + dj
            guard ni >= 0, nj >= 0, ni < m.width, nj < m.height else { continue }
            let nk = nj * m.width + ni
            if m.bits[nk] && seen.insert(nk).inserted { stack.append(nk) }
        }
    }
    return seen.count == m.filledCount
}

struct State: Hashable {
    var placements: [Placement]
    var presets: [Int]
}

/// Breadth-first search over moves. Returns the shortest move count to a goal state.
func bfs(level: Level, from start: State, moves: [Move], maxStates: Int = 200_000, goal: (State) -> Bool) -> (Int, State)? {
    if goal(start) { return (0, start) }
    var seen: Set<State> = [start]
    var frontier = [start]
    var depth = 0
    while !frontier.isEmpty && seen.count < maxStates {
        depth += 1
        var next: [State] = []
        for s in frontier {
            for mv in moves {
                guard let r = PuzzleState.result(level: level, placements: s.placements, lightPresets: s.presets, move: mv)
                else { continue }
                let n = State(placements: r.placements, presets: r.lightPresets)
                guard seen.insert(n).inserted else { continue }
                if goal(n) { return (depth, n) }
                next.append(n)
            }
        }
        frontier = next
    }
    return nil
}

func matches(_ level: Level, _ targets: [ShadowMask], _ s: State) -> Bool {
    let masks = PuzzleState.masks(level: level, placements: s.placements, lightPresets: s.presets)
    return zip(masks, targets).allSatisfy { MatchEvaluator.iou($0, $1) >= MatchEvaluator.solvedThreshold }
}

func randomPlacement(_ shape: Polycube, board: Board, rng: inout SplitMix64) -> Placement? {
    let o = Orientation.all.randomElement(using: &rng)!
    let e = shape.extent(o)
    guard e.x <= board.size.x, e.y <= board.size.y, e.z <= board.size.z else { return nil }
    let p = Int3(Int.random(in: 0...(board.size.x - e.x), using: &rng),
                 Int.random(in: 0...(board.size.y - e.y), using: &rng),
                 Int.random(in: 0...(board.size.z - e.z), using: &rng))
    return Placement(orientation: o, position: p)
}

// MARK: - Generation

func generate(world: Int, index: Int, number: Int, rng: inout SplitMix64) -> Level {
    let cfg = config(world: world, index: index)
    let board = Board(size: cfg.board)
    let id = "\(world)-\(index)"

    for _ in 0..<5000 {
        // 1. Pick distinct shapes and a valid solved arrangement.
        var shapes: [Polycube] = []
        for pool in cfg.pools {
            let choices = pool.filter { !shapes.contains($0) }
            shapes.append((choices.isEmpty ? pool : choices).randomElement(using: &rng)!)
        }
        var solution: [Placement] = []
        for s in shapes {
            guard let p = randomPlacement(s, board: board, rng: &rng) else { break }
            solution.append(p)
        }
        guard solution.count == shapes.count else { continue }

        var lights = cfg.lights
        for k in lights.indices where lights[k].isAdjustable {
            lights[k].solution = Int.random(in: 0..<lights[k].presets.count, using: &rng)
        }
        var level = Level(id: id, world: world, index: index, number: number, name: "", board: board,
                          shapes: shapes, lights: lights, start: solution, solution: solution, par: 0,
                          hint: hints[id])
        guard PuzzleState.isValid(level: level, placements: solution) else { continue }

        let targets = level.targetMasks()
        // Each wall's target should read as one connected figure that every piece contributes to.
        guard targets.allSatisfy(connected) else { continue }
        if shapes.count > 1 {
            let distinct = (0..<shapes.count).allSatisfy { drop in
                let others = zip(shapes, solution).enumerated().filter { $0.offset != drop }.flatMap { $0.element.0.worldCells($0.element.1) }
                return zip(level.lights, targets).contains { l, t in
                    ShadowProjector.project(cells: others, direction: l.presets[l.solution], wall: l.wall, board: board) != t
                }
            }
            guard distinct else { continue }
        }

        // 2. Scramble from the solution with shadow-relevant moves.
        let axes = level.shadowAxes
        let scrambleMoves = Move.allMoves(pieceCount: shapes.count, lights: lights).filter {
            if case let .translate(_, by) = $0 {
                return (by.x != 0 && axes.contains(.x)) || (by.y != 0 && axes.contains(.y)) || (by.z != 0 && axes.contains(.z))
            }
            return true
        }
        var s = State(placements: solution, presets: lights.map(\.solution))
        var applied = 0
        var guardCount = 0
        while applied < cfg.scramble && guardCount < 200 {
            guardCount += 1
            let mv = scrambleMoves.randomElement(using: &rng)!
            if let r = PuzzleState.result(level: level, placements: s.placements, lightPresets: s.presets, move: mv) {
                s = State(placements: r.placements, presets: r.lightPresets)
                applied += 1
            }
        }
        for k in lights.indices where lights[k].isAdjustable && s.presets[k] == lights[k].solution {
            s.presets[k] = (s.presets[k] + 1) % lights[k].presets.count
        }
        level.start = s.placements
        for k in lights.indices { level.lights[k].start = s.presets[k] }

        // Start must look clearly unsolved.
        let startScores = zip(PuzzleState.masks(level: level, placements: s.placements, lightPresets: s.presets), targets)
            .map { MatchEvaluator.iou($0, $1) }
        guard (startScores.min() ?? 1) < 0.5 else { continue }

        // 3. Par: exact shortest solve for single pieces; a constructive piece-by-piece path otherwise.
        let start = State(placements: level.start, presets: level.lights.map(\.start))
        let par: Int
        if shapes.count == 1 {
            guard let (d, _) = bfs(level: level, from: start, moves: scrambleMoves, goal: { matches(level, targets, $0) })
            else { continue }
            par = d
        } else {
            var best: Int?
            let orders: [[Int]] = shapes.count == 2 ? [[0, 1], [1, 0]]
                : [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
            for order in orders {
                var cur = start
                var total = 0
                var ok = true
                for p in order {
                    let target = Set(shapes[p].worldCells(solution[p]))
                    let pieceMoves = scrambleMoves.filter {
                        switch $0 {
                        case let .translate(piece, _), let .rotate(piece, _, _): return piece == p
                        case .cycleLight: return false
                        }
                    }
                    guard let (d, reached) = bfs(level: level, from: cur, moves: pieceMoves, maxStates: 60_000,
                                                 goal: { Set(shapes[p].worldCells($0.placements[p])) == target })
                    else { ok = false; break }
                    total += d
                    cur = reached
                }
                guard ok else { continue }
                for k in lights.indices where lights[k].isAdjustable {
                    let n = lights[k].presets.count
                    total += (lights[k].solution - cur.presets[k] + n) % n
                }
                best = min(best ?? .max, total)
            }
            guard let b = best else { continue }
            par = b
        }
        guard par >= cfg.minPar else { continue }
        level.par = par
        level.name = "\(adjectives[(number * 7) % adjectives.count]) \(nouns[(number * 11 + world) % nouns.count])"
        return level
    }
    fatalError("Could not generate level \(id)")
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "levels.json"
var rng = SplitMix64(state: 0x5_4AD0_A7C4)
var levels: [Level] = []
var number = 1
for world in 1...4 {
    for index in 1...15 {
        let l = generate(world: world, index: index, number: number, rng: &rng)
        print("\(l.id)\t#\(l.number)\t\(l.name)\tpieces=\(l.shapes.count)\tpar=\(l.par)")
        levels.append(l)
        number += 1
    }
}
let enc = JSONEncoder()
enc.outputFormatting = [.sortedKeys]
try enc.encode(levels).write(to: URL(fileURLWithPath: out))
print("Wrote \(levels.count) levels to \(out)")
