import Foundation

/// Daily-puzzle streaks with protection: one missed day is forgiven, at most once every 7 days.
/// Two missed days in a row always end the streak. Today doesn't count as missed until it's over.
public enum DailyStreak {
    /// How far apart (in days) two forgiven misses must be.
    public static let protectionInterval = 7

    public struct Result: Equatable, Sendable {
        /// Days solved in the current streak (forgiven days don't add to it).
        public var count: Int
        /// Missed days the protection covered, newest first, as "yyyy-MM-dd".
        public var protectedDays: [String]
        /// Whether a miss today (or tomorrow, if today is solved) would be forgiven.
        public var protectionReady: Bool
        /// The last day the streak survives if the player doesn't play again ("yyyy-MM-dd"), nil if no streak.
        public var aliveThrough: String?
    }

    public static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// The longest streak ever reached (same protection rules), for the stats screen.
    public static func longest(solvedDays: Set<String>, calendar: Calendar = .current) -> Int {
        var best = 0
        for key in solvedDays {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
            else { continue }
            // The streak as it stood at the end of that day.
            let upToThen = solvedDays.filter { $0 <= key }
            best = max(best, compute(solvedDays: upToThen, today: day, calendar: calendar).count)
        }
        return best
    }

    public static func compute(solvedDays: Set<String>, today: Date, calendar: Calendar = .current) -> Result {
        func key(_ offset: Int) -> String {
            dayKey(calendar.date(byAdding: .day, value: offset, to: today)!, calendar: calendar)
        }
        // Walk back from today (or yesterday if today isn't solved yet).
        var offset = solvedDays.contains(key(0)) ? 0 : -1
        var count = 0
        var protectedOffsets: [Int] = []
        while offset > -3650 {
            if solvedDays.contains(key(offset)) {
                count += 1
                offset -= 1
                continue
            }
            // A single missed day, with a solved day before it, can be forgiven once per interval.
            let lastProtected = protectedOffsets.last
            let farEnough = lastProtected.map { $0 - offset >= protectionInterval } ?? true
            if count > 0 || solvedDays.contains(key(offset - 1)) {
                if solvedDays.contains(key(offset - 1)) && farEnough {
                    protectedOffsets.append(offset)
                    offset -= 1
                    continue
                }
            }
            break
        }
        if count == 0 { protectedOffsets = [] }

        // Would the next possible miss be forgiven?
        let nextMiss = solvedDays.contains(key(0)) ? 1 : 0
        let ready = protectedOffsets.first.map { nextMiss - $0 >= protectionInterval } ?? true

        // Last day the streak lives on without playing: the day after the last solve,
        // or one more day if that miss would be forgiven.
        var alive: String?
        if count > 0 {
            let lastSolved = solvedDays.contains(key(0)) ? 0 : (solvedDays.contains(key(-1)) ? -1 : -2)
            let firstMiss = lastSolved + 1
            // Forgiven if it already was (yesterday was the protected day), or protection is ready for it.
            let forgiven = protectedOffsets.contains(firstMiss)
                || (protectedOffsets.first.map { firstMiss - $0 >= protectionInterval } ?? true)
            alive = key(firstMiss + (forgiven ? 1 : 0))
        }
        return Result(count: count, protectedDays: protectedOffsets.map(key), protectionReady: ready, aliveThrough: alive)
    }
}
