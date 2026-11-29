import Foundation
import Testing
@testable import ShadowCore

@Suite struct GeometryTests {
    @Test func twentyFourDistinctOrientations() {
        #expect(Orientation.all.count == 24)
        #expect(Set(Orientation.all).count == 24)
        #expect(Orientation.all[0] == .identity)
    }

    @Test func quarterTurnsComposeToIdentity() {
        for axis in Axis.allCases {
            var o = Orientation.identity
            for _ in 0..<4 { o = o.then(.quarterTurn(axis, positive: true)) }
            #expect(o == .identity)
            #expect(Orientation.quarterTurn(axis, positive: true).then(.quarterTurn(axis, positive: false)) == .identity)
        }
    }

    @Test func orientationRoundTripsThroughJSON() throws {
        let p = Placement(orientation: Orientation.all[17], position: Int3(1, 2, 3))
        let data = try JSONEncoder().encode(p)
        #expect(try JSONDecoder().decode(Placement.self, from: data) == p)
    }

    @Test func rotationPreservesCellsAndSwapsExtent() {
        let l = Polycube([Int3(0, 0, 0), Int3(1, 0, 0), Int3(2, 0, 0), Int3(0, 1, 0)])
        #expect(l.extent(.identity) == Int3(3, 2, 1))
        #expect(l.extent(.rotZ) == Int3(2, 3, 1))
        #expect(l.extent(.rotY) == Int3(1, 2, 3))
        for o in Orientation.all {
            let cells = l.worldCells(Placement(orientation: o, position: .zero))
            #expect(Set(cells).count == 4)
            #expect(cells.allSatisfy { $0.x >= 0 && $0.y >= 0 && $0.z >= 0 })
        }
    }
}

@Suite struct ProjectorTests {
    let board = Board(size: Int3(5, 5, 4))

    func filledUnits(_ m: ShadowMask) -> Double { Double(m.filledCount) / Double(m.resolution * m.resolution) }

    @Test func straightLightCastsExactCellSquare() {
        let m = ShadowProjector.project(cells: [Int3(2, 1, 3)], direction: Vec3(0, 0, -1), wall: .back, board: board)
        #expect(filledUnits(m) == 1)
        let b = m.filledBounds!
        let r = Double(m.resolution)
        #expect(m.originU + Double(b.minI) / r == 2)
        #expect(m.originV + Double(b.minJ) / r == 1)
    }

    @Test func depthDoesNotMatterForStraightLight() {
        let near = ShadowProjector.project(cells: [Int3(1, 1, 0)], direction: Vec3(0, 0, -1), wall: .back, board: board)
        let far = ShadowProjector.project(cells: [Int3(1, 1, 3)], direction: Vec3(0, 0, -1), wall: .back, board: board)
        #expect(near == far)
    }

    @Test func obliqueLightShiftsByDepth() {
        // Light moving toward -x as it travels to the wall: a cell 2 units out lands 1 unit left.
        let d = Vec3(-0.5, 0, -1)
        let atWall = ShadowProjector.project(cells: [Int3(3, 1, 0)], direction: d, wall: .back, board: board)
        let out = ShadowProjector.project(cells: [Int3(3, 1, 2)], direction: d, wall: .back, board: board)
        #expect(atWall != out)
        let r = Double(out.resolution)
        let outMin = out.originU + Double(out.filledBounds!.minI) / r
        // The far face (z = 3) projects to x = 3 - 1.5 = 1.5.
        #expect(outMin == 1.5)
    }

    @Test func leftWallUsesZY() {
        let m = ShadowProjector.project(cells: [Int3(4, 2, 1)], direction: Vec3(-1, 0, 0), wall: .left, board: board)
        #expect(filledUnits(m) == 1)
        let b = m.filledBounds!
        let r = Double(m.resolution)
        #expect(m.originU + Double(b.minI) / r == 1)
        #expect(m.originV + Double(b.minJ) / r == 2)
    }

    @Test func iouBasics() {
        let a = ShadowProjector.project(cells: [Int3(0, 0, 0)], direction: Vec3(0, 0, -1), wall: .back, board: board)
        let b = ShadowProjector.project(cells: [Int3(0, 0, 0), Int3(1, 0, 0)], direction: Vec3(0, 0, -1), wall: .back, board: board)
        #expect(MatchEvaluator.iou(a, a) == 1)
        #expect(abs(MatchEvaluator.iou(a, b) - 0.5) < 1e-9)
    }
}

@Suite struct PuzzleStateTests {
    func simpleLevel() -> Level {
        let shape = Polycube([Int3(0, 0, 0), Int3(1, 0, 0), Int3(0, 1, 0)])
        return Level(id: "t", world: 1, index: 1, number: 1, name: "Test", board: Board(size: Int3(4, 4, 2)),
                     shapes: [shape], lights: [LightSpec(wall: .back, presets: [Vec3(0, 0, -1)])],
                     start: [Placement(position: Int3(0, 0, 0))],
                     solution: [Placement(position: Int3(1, 0, 0))], par: 1)
    }

    @Test func moveSolvesAndUndoRestores() {
        var s = PuzzleState(level: simpleLevel())
        #expect(!s.isSolved)
        let moved = s.apply(.translate(piece: 0, by: Int3(1, 0, 0)))
        #expect(moved)
        #expect(s.isSolved)
        #expect(s.moveCount == 1)
        #expect(s.stars == 3)
        let undone = s.undo()
        #expect(undone)
        #expect(!s.isSolved)
        #expect(s.moveCount == 0)
    }

    @Test func blockedMovesDoNothing() {
        var s = PuzzleState(level: simpleLevel())
        let left = s.apply(.translate(piece: 0, by: Int3(-1, 0, 0)))
        let down = s.apply(.translate(piece: 0, by: Int3(0, -1, 0)))
        #expect(!left && !down)
        #expect(s.moveCount == 0)
        #expect(!s.canUndo)
    }

    @Test func rotationStaysInsideBoard() {
        var s = PuzzleState(level: simpleLevel())
        s.apply(.translate(piece: 0, by: Int3(2, 2, 0)))
        for axis in Axis.allCases {
            s.apply(.rotate(piece: 0, axis: axis, positive: true))
            #expect(s.cells(ofPiece: 0).allSatisfy(s.level.board.contains))
        }
    }

    @Test func starsByMoves() {
        #expect(StarRating.stars(moves: 4, par: 4) == 3)
        #expect(StarRating.stars(moves: 7, par: 4) == 2)
        #expect(StarRating.stars(moves: 8, par: 4) == 1)
    }
}

@Suite struct LevelPackTests {
    let levels = (try? LevelCatalog.loadBundled()) ?? []

    @Test func packHasSixtyLevelsInFourWorlds() {
        #expect(levels.count == 60)
        #expect(Set(levels.map(\.id)).count == 60)
        #expect(levels.map(\.number) == Array(1...60))
        for w in 1...4 { #expect(levels.filter { $0.world == w }.count == 15) }
        #expect(Set(levels.map(\.name)).count == 60, "Level names should be unique")
    }

    @Test func everyLevelIsValidUnsolvedAtStartAndSolvedBySolution() {
        for l in levels {
            #expect(PuzzleState.isValid(level: l, placements: l.start), "\(l.id) start invalid")
            #expect(PuzzleState.isValid(level: l, placements: l.solution), "\(l.id) solution invalid")
            #expect(l.par >= 1)
            let state = PuzzleState(level: l)
            #expect(!state.isSolved, "\(l.id) starts solved")
            let solved = PuzzleState.masks(level: l, placements: l.solution, lightPresets: l.lights.map(\.solution))
            #expect(solved == state.targets, "\(l.id) solution does not reproduce target")
            #expect(state.targets.allSatisfy { $0.filledCount > 0 })
        }
    }
}

@Suite struct UnlockPolicyTests {
    let levels = (try? LevelCatalog.loadBundled()) ?? []

    @Test func progressionAndPaywall() throws {
        let first = try #require(levels.first)
        let second = levels[1]
        let paid = levels[UnlockPolicy.freeLevelCount]
        #expect(UnlockPolicy.state(of: first, completed: [], ordered: levels, purchased: false) == .unlocked)
        #expect(UnlockPolicy.state(of: second, completed: [], ordered: levels, purchased: false) == .needsPrevious)
        #expect(UnlockPolicy.state(of: second, completed: [first.id], ordered: levels, purchased: false) == .unlocked)
        let allFree = Set(levels.prefix(UnlockPolicy.freeLevelCount).map(\.id))
        #expect(UnlockPolicy.state(of: paid, completed: allFree, ordered: levels, purchased: false) == .needsPurchase)
        #expect(UnlockPolicy.state(of: paid, completed: allFree, ordered: levels, purchased: true) == .unlocked)
    }
}

@Suite struct SolverTests {
    /// Every bundled level must have a replayable solution no longer than its par.
    @Test func everyLevelHasAParSolution() throws {
        for level in try LevelCatalog.loadBundled() {
            let moves = try #require(Solver.solution(for: level), "no solution for \(level.id)")
            #expect(moves.count <= level.par, "\(level.id): \(moves.count) moves, par \(level.par)")
            var state = PuzzleState(level: level)
            for move in moves {
                let applied = state.apply(move)
                #expect(applied, "\(level.id): move \(move) was blocked")
            }
            #expect(state.isSolved, "\(level.id): replay did not solve the level")
        }
    }
}

@Suite struct DailyTests {
    @Test func dailyIsDeterministicAndSolvable() throws {
        let a = try #require(LevelGenerator.daily(year: 2026, month: 11, day: 28, weekday: 7))
        let b = try #require(LevelGenerator.daily(year: 2026, month: 11, day: 28, weekday: 7))
        #expect(a == b)
        #expect(a.id == "daily-2026-11-28")
        let other = try #require(LevelGenerator.daily(year: 2026, month: 11, day: 29, weekday: 1))
        #expect(other.start != a.start || other.shapes != a.shapes)
    }

    /// A full week of dailies must generate and be solvable within par.
    @Test func aWeekOfDailiesSolves() throws {
        for (offset, weekday) in [2, 3, 4, 5, 6, 7, 1].enumerated() {
            let level = try #require(LevelGenerator.daily(year: 2027, month: 1, day: 4 + offset, weekday: weekday))
            let moves = try #require(Solver.solution(for: level))
            #expect(moves.count <= level.par)
            var state = PuzzleState(level: level)
            for move in moves { _ = state.apply(move) }
            #expect(state.isSolved)
        }
    }
}

@Suite struct ShareGridTests {
    @Test func cellRowsCropAndOrientTopDown() {
        // An L: two cells tall on the left, plus one cell to the right at the bottom.
        let board = Board(size: Int3(4, 4, 2))
        let cells = [Int3(1, 0, 0), Int3(1, 1, 0), Int3(2, 0, 0)]
        let mask = ShadowProjector.project(cells: cells, direction: Vec3(0, 0, -1), wall: .back, board: board)
        #expect(mask.cellRows(filled: "#", empty: ".") == ["#.", "##"])
        #expect(mask.cellRows(filled: "#", empty: ".", mirrored: true) == [".#", "##"])
    }
}

@Suite struct HintSolverTests {
    /// Hints solve from the player's current position, not just the start.
    @Test func solvesFromMidGamePositions() throws {
        for level in try LevelCatalog.loadBundled() {
            var state = PuzzleState(level: level)
            // Wander off the start with a few legal moves.
            for move in Solver.shadowRelevantMoves(for: level).prefix(3) { _ = state.apply(move) }
            guard !state.isSolved else { continue }
            let moves = try #require(Solver.solution(for: level, placements: state.placements, lightPresets: state.lightPresets),
                                     "no hint path for \(level.id)")
            for move in moves { _ = state.apply(move) }
            #expect(state.isSolved, "\(level.id): hint path did not solve")
        }
    }
}

@Suite struct DailyStreakTests {
    let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    var today: Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12))! }
    func days(_ offsets: [Int]) -> Set<String> {
        Set(offsets.map { DailyStreak.dayKey(cal.date(byAdding: .day, value: $0, to: today)!, calendar: cal) })
    }

    @Test func consecutiveDays() {
        let r = DailyStreak.compute(solvedDays: days([0, -1, -2]), today: today, calendar: cal)
        #expect(r.count == 3)
        #expect(r.protectedDays.isEmpty)
        #expect(r.protectionReady)
    }

    @Test func todayNotPlayedYetIsNotAMiss() {
        let r = DailyStreak.compute(solvedDays: days([-1, -2]), today: today, calendar: cal)
        #expect(r.count == 2)
        #expect(r.protectedDays.isEmpty)
    }

    @Test func oneMissedDayIsForgiven() {
        // Solved today, missed yesterday, solved the 3 days before.
        let r = DailyStreak.compute(solvedDays: days([0, -2, -3, -4]), today: today, calendar: cal)
        #expect(r.count == 4)
        #expect(r.protectedDays == ["2026-11-27"])
        #expect(!r.protectionReady)
    }

    @Test func twoMissesWithinAWeekBreakTheStreak() {
        // Misses on -1 and -4: only the newest is forgiven, so the streak stops at the older miss.
        let r = DailyStreak.compute(solvedDays: days([0, -2, -3, -5, -6]), today: today, calendar: cal)
        #expect(r.count == 3)
        #expect(r.protectedDays == ["2026-11-27"])
    }

    @Test func missesAWeekApartAreBothForgiven() {
        var solved = Array(-12...0)
        solved.removeAll { $0 == -1 || $0 == -8 }
        let r = DailyStreak.compute(solvedDays: days(solved), today: today, calendar: cal)
        #expect(r.count == 11)
        #expect(r.protectedDays.count == 2)
    }

    @Test func twoMissedDaysInARowEndTheStreak() {
        let r = DailyStreak.compute(solvedDays: days([-3, -4]), today: today, calendar: cal)
        #expect(r.count == 0)
        #expect(r.aliveThrough == nil)
    }

    @Test func missedYesterdayStillAliveToday() {
        // Last solved the day before yesterday; yesterday is forgiven, so today keeps it alive.
        let r = DailyStreak.compute(solvedDays: days([-2, -3]), today: today, calendar: cal)
        #expect(r.count == 2)
        #expect(r.aliveThrough == "2026-11-28")
    }

    @Test func longestStreakLooksAtHistory() {
        // An old 5-day run (with one forgiven miss), then a gap, then a current 2-day run.
        var solved = [-20, -19, -17, -16, -15] // -18 forgiven
        solved += [0, -1]
        let set = days(solved)
        #expect(DailyStreak.longest(solvedDays: set, calendar: cal) == 5)
        #expect(DailyStreak.compute(solvedDays: set, today: today, calendar: cal).count == 2)
    }

    @Test func aliveThroughIncludesTheForgivenDay() {
        let r = DailyStreak.compute(solvedDays: days([0, -1]), today: today, calendar: cal)
        // Missing tomorrow would be forgiven, so the streak lives through the day after tomorrow.
        #expect(r.aliveThrough == "2026-11-30")
    }
}

@Suite struct EndlessTests {
    @Test func sameSeedSamePuzzle() throws {
        let a = try #require(LevelGenerator.endless(seed: 42, difficulty: .tricky))
        let b = try #require(LevelGenerator.endless(seed: 42, difficulty: .tricky))
        #expect(a == b)
        #expect(a.id == "endless-1-42")
    }

    /// Every difficulty produces puzzles that start unsolved and can be solved within par.
    @Test func puzzlesAreSolvable() throws {
        for difficulty in LevelGenerator.Difficulty.allCases {
            for seed in UInt64(1)...6 {
                let level = try #require(LevelGenerator.endless(seed: seed, difficulty: difficulty),
                                         "no puzzle for \(difficulty) seed \(seed)")
                var state = PuzzleState(level: level)
                #expect(!state.isSolved)
                let moves = try #require(Solver.solution(for: level))
                #expect(moves.count <= level.par)
                for m in moves { _ = state.apply(m) }
                #expect(state.isSolved, "\(difficulty) seed \(seed)")
            }
        }
    }
}

@Suite struct ProgressMergeTests {
    @Test func bestStarsWinAndNothingIsLost() {
        let merged = ProgressMerge.stars(local: ["1-1": 3, "1-2": 1], remote: ["1-2": 2, "1-3": 1])
        #expect(merged == ["1-1": 3, "1-2": 2, "1-3": 1])
    }

    @Test func countersTakeTheLarger() {
        #expect(ProgressMerge.counter(local: 40, remote: 55) == 55)
        #expect(ProgressMerge.counter(local: 70, remote: 55) == 70)
    }

    @Test func resetRules() {
        #expect(ProgressMerge.reset(remoteResetAt: 0, lastSeen: nil) == .none)
        // First sync: adopt an old reset without wiping this device's progress.
        #expect(ProgressMerge.reset(remoteResetAt: 100, lastSeen: nil) == .adopt(100))
        // A newer reset from another device wipes; an already-seen one doesn't.
        #expect(ProgressMerge.reset(remoteResetAt: 200, lastSeen: 100) == .wipe(200))
        #expect(ProgressMerge.reset(remoteResetAt: 100, lastSeen: 100) == .none)
    }
}

@Suite struct ProgressSummaryTests {
    @Test func countsParAndPerfectWorlds() throws {
        let levels = try LevelCatalog.loadBundled()
        var stars: [String: Int] = [:]
        for l in levels where l.world == 1 { stars[l.id] = 3 }     // world 1 perfect
        stars[levels.first { $0.world == 2 }!.id] = 2               // one world-2 level, 2 stars
        stars["daily-2026-11-28"] = 3                               // not a pack level: ignored
        let s = ProgressSummary(levels: levels, stars: stars)
        #expect(s.levelsSolved == 16)
        #expect(s.atPar == 15)
        #expect(s.perfectWorlds == [1])
        #expect(s.totalStars == 47)
    }
}

@Suite struct GestureStepperTests {
    @Test func dragFollowsTheClosestAxis() {
        // x moves 40pt right per cell, y moves 40pt up per cell (screen y grows downward).
        var d = DragStepper(axes: [.init(step: Int3(1, 0, 0), dx: 40, dy: 0),
                                   .init(step: Int3(0, 1, 0), dx: 0, dy: -40)])
        #expect(d.steps(translationX: 20, translationY: 0).isEmpty)          // half a cell: nothing yet
        #expect(d.steps(translationX: 30, translationY: 4) == [Int3(1, 0, 0)])
        #expect(d.steps(translationX: 40, translationY: -60) == [Int3(0, 1, 0)])
    }

    @Test func fastFlickCoversSeveralCells() {
        var d = DragStepper(axes: [.init(step: Int3(1, 0, 0), dx: 40, dy: 0)])
        #expect(d.steps(translationX: -130, translationY: 0) == [Int3(-1, 0, 0), Int3(-1, 0, 0), Int3(-1, 0, 0)])
    }

    @Test func twistRollsWithSlack() {
        var t = TwistStepper()
        #expect(t.rolls(rotation: 0.8).isEmpty)                 // ~46°: below the 54° trigger
        #expect(t.rolls(rotation: 1.0) == [false])              // ~57° clockwise: roll right
        #expect(t.rolls(rotation: 0.9).isEmpty)                 // easing back a little: no flip
        #expect(t.rolls(rotation: 0.0) == [true])               // back to start: undo it
        #expect(t.rolls(rotation: -1.0) == [true])              // counterclockwise: roll left
    }
}
