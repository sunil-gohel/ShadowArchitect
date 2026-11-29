import Foundation

// Pure app logic (no UI, no iCloud, no gestures), kept here so it can be unit tested on the Mac.

/// Rules for combining progress from this device with progress synced from iCloud.
public enum ProgressMerge {
    /// Best stars per level win, so a merge never loses progress.
    public static func stars(local: [String: Int], remote: [String: Int]) -> [String: Int] {
        local.merging(remote) { max($0, $1) }
    }

    /// Lifetime counters only ever grow on each device, so the larger value is the right one.
    public static func counter(local: Int, remote: Int) -> Int { max(local, remote) }

    public enum ResetAction: Equatable, Sendable {
        /// Nothing to do.
        case none
        /// First sync on this device: remember the old reset, but keep local progress.
        case adopt(Double)
        /// Another device reset progress since we last looked: wipe local progress.
        case wipe(Double)
    }

    /// What to do about a "Reset Progress" made on another device.
    /// - Parameters:
    ///   - remoteResetAt: the reset time stored in iCloud (0 = never reset).
    ///   - lastSeen: the last reset time this device applied (nil = never synced).
    public static func reset(remoteResetAt: Double, lastSeen: Double?) -> ResetAction {
        guard remoteResetAt > 0 else { return .none }
        guard let lastSeen else { return .adopt(remoteResetAt) }
        return remoteResetAt > lastSeen ? .wipe(remoteResetAt) : .none
    }
}

/// Level-progress numbers for the stats screen.
public struct ProgressSummary: Equatable, Sendable {
    public var levelsSolved: Int
    /// Levels with three stars (solved in par moves or fewer).
    public var atPar: Int
    /// World numbers where every level has three stars.
    public var perfectWorlds: [Int]
    public var totalStars: Int

    public init(levels: [Level], stars: [String: Int]) {
        let ids = Set(levels.map(\.id))
        let mine = stars.filter { ids.contains($0.key) }
        levelsSolved = mine.count
        atPar = mine.values.filter { $0 == 3 }.count
        totalStars = mine.values.reduce(0, +)
        perfectWorlds = Set(levels.map(\.world)).sorted().filter { w in
            levels.filter { $0.world == w }.allSatisfy { stars[$0.id] == 3 }
        }
    }
}

/// Turns finger travel while dragging a piece into whole-cell steps.
/// `axes` are the screen-space vectors of one cell along each board axis the piece may move on.
public struct DragStepper: Sendable {
    public struct Axis: Sendable {
        public var step: Int3
        public var dx: Double
        public var dy: Double
        public init(step: Int3, dx: Double, dy: Double) {
            self.step = step
            self.dx = dx
            self.dy = dy
        }
    }

    public var axes: [Axis]
    /// Finger travel already turned into steps.
    public private(set) var consumedX = 0.0
    public private(set) var consumedY = 0.0
    /// A step fires once the finger has gone this fraction of a cell along an axis.
    public static let threshold = 0.6

    public init(axes: [Axis]) { self.axes = axes }

    /// Steps for the drag's total translation so far (a fast flick can cover several cells).
    public mutating func steps(translationX tx: Double, translationY ty: Double) -> [Int3] {
        var out: [Int3] = []
        for _ in 0..<6 {
            let rx = tx - consumedX, ry = ty - consumedY
            var best: (axis: Axis, cells: Double)?
            for a in axes {
                let len2 = a.dx * a.dx + a.dy * a.dy
                guard len2 > 0 else { continue }
                let cells = (rx * a.dx + ry * a.dy) / len2
                if abs(cells) > abs(best?.cells ?? 0) { best = (a, cells) }
            }
            guard let b = best, abs(b.cells) >= Self.threshold else { break }
            let sign: Double = b.cells > 0 ? 1 : -1
            consumedX += b.axis.dx * sign
            consumedY += b.axis.dy * sign
            let s = Int(sign)
            out.append(Int3(b.axis.step.x * s, b.axis.step.y * s, b.axis.step.z * s))
        }
        return out
    }
}

/// Turns a two-finger twist into quarter-turn rolls, with a little slack so a finger
/// resting near the threshold can't flip the piece back and forth.
public struct TwistStepper: Sendable {
    /// Twist angle (radians) already turned into rolls.
    public private(set) var consumed = 0.0
    public static let quarter = Double.pi / 2
    /// A roll fires at 54° past the last one, leaving 20° of slack before it reverses.
    public static let trigger = Double.pi * 0.3

    public init() {}

    /// Rolls for the gesture's total rotation so far: true = counterclockwise ("Roll left").
    public mutating func rolls(rotation: Double) -> [Bool] {
        var out: [Bool] = []
        while rotation - consumed >= Self.trigger {
            consumed += Self.quarter
            out.append(false)
        }
        while rotation - consumed <= -Self.trigger {
            consumed -= Self.quarter
            out.append(true)
        }
        return out
    }
}
