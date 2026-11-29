import Foundation
import Observation
import ShadowCore
import WidgetKit

/// App-wide state: the level pack, saved progress, navigation and the store.
@MainActor
@Observable
final class AppModel {
    let levels: [Level]
    let store: StoreManager
    var path: [Route] = []
    var showStore = false
    /// Set by "Replay Tutorial"; level 1-1 shows the tutorial even if it was done before.
    var tutorialRequested = false

    /// Best star count per completed level id.
    private(set) var stars: [String: Int]

    /// Days ("2026-11-28") whose daily puzzle was solved.
    private(set) var dailyCompleted: Set<String>
    @ObservationIgnored private var dailyCache: [String: Level] = [:]
    private static let dailyKey = "daily.completed"

    /// Lifetime counters for the stats screen.
    private(set) var totalMoves: Int
    private(set) var totalSolves: Int
    private static let movesKey = "stats.totalMoves"
    private static let solvesKey = "stats.totalSolves"
    /// Endless-mode puzzles solved (all difficulties).
    private(set) var endlessSolved: Int
    private static let endlessKey = "stats.endlessSolved"

    init(defaults: UserDefaults = .standard) {
        self.levels = (try? LevelCatalog.loadBundled()) ?? []
        self.store = StoreManager()
        self.defaults = defaults
        self.stars = ProgressStore.load(from: defaults)
        self.dailyCompleted = Set(defaults.stringArray(forKey: Self.dailyKey) ?? [])
        self.totalMoves = defaults.integer(forKey: Self.movesKey)
        self.totalSolves = defaults.integer(forKey: Self.solvesKey)
        self.endlessSolved = defaults.integer(forKey: Self.endlessKey)
        startCloudSync()
    }

    private let defaults: UserDefaults

    var completedIDs: Set<String> { Set(stars.keys) }
    var totalStars: Int { stars.values.reduce(0, +) }
    var maxStars: Int { levels.count * 3 }

    func level(id: String) -> Level? { levels.first { $0.id == id } }

    func levels(inWorld w: Int) -> [Level] { levels.filter { $0.world == w } }

    func lockState(_ level: Level) -> UnlockPolicy.State {
        UnlockPolicy.state(of: level, completed: completedIDs, ordered: levels, purchased: store.isPurchased)
    }

    func next(after level: Level) -> Level? {
        guard !level.isDaily && !level.isEndless else { return nil }
        return levels.first { $0.number == level.number + 1 }
    }

    // MARK: - Daily puzzle

    /// The daily puzzle appears once the tutorial levels are done.
    var dailyAvailable: Bool { completedIDs.count >= 3 }

    /// Today's date as "2026-11-28" in the player's calendar.
    var todayKey: String { Self.dayKey(Date()) }
    var dailySolvedToday: Bool { dailyCompleted.contains(todayKey) }

    /// Consecutive days solved, counting back from today (or from yesterday if today is still open).
    /// Streak with protection (one missed day forgiven per week); see ShadowCore's DailyStreak.
    var streakInfo: DailyStreak.Result {
        DailyStreak.compute(solvedDays: dailyCompleted, today: Date())
    }

    var dailyStreak: Int { streakInfo.count }

    /// True when yesterday was missed but forgiven, and today's puzzle isn't solved yet.
    var streakNeedsToday: Bool {
        let yesterday = Self.dayKey(Calendar.current.date(byAdding: .day, value: -1, to: Date())!)
        return !dailySolvedToday && streakInfo.protectedDays.first == yesterday && dailyStreak > 0
    }

    /// "6h 12m", "12m" or "under a minute" until the next daily puzzle (local midnight).
    static func timeUntilNextDaily(from now: Date = Date()) -> String {
        let cal = Calendar.current
        let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        let minutes = Int(midnight.timeIntervalSince(now) / 60)
        if minutes < 1 { return String(localized: "under a minute") }
        // Localized short form, e.g. "6h 12m" (English), "6 h 12 min" (German).
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Generates (once per day, off the main thread) the puzzle for a day key.
    func dailyLevel(for key: String) async -> Level? {
        if let cached = dailyCache[key] { return cached }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return nil }
        let weekday = Calendar.current.component(.weekday, from: date)
        let level = await Task.detached(priority: .userInitiated) {
            LevelGenerator.daily(year: parts[0], month: parts[1], day: parts[2], weekday: weekday)
        }.value
        dailyCache[key] = level
        return level
    }

    // MARK: - Endless mode

    /// Endless mode comes with the full game.
    var endlessAvailable: Bool { store.isPurchased }

    func openEndless(_ difficulty: LevelGenerator.Difficulty) {
        path.append(.endless(difficulty: difficulty.rawValue, seed: UInt64.random(in: 1...UInt64(UInt32.max))))
    }

    /// Replaces the solved endless puzzle with a new one of the same difficulty.
    func nextEndless(after level: Level) {
        guard let difficulty = level.endlessDifficulty else { return }
        if !path.isEmpty { path.removeLast() }
        openEndless(difficulty)
    }

    func openDaily() {
        path.append(.daily(day: todayKey))
    }

    /// The first unlocked level the player has not finished yet (or the last one).
    var continueLevel: Level? {
        levels.first { stars[$0.id] == nil && lockState($0) == .unlocked } ?? levels.last { lockState($0) == .unlocked }
    }

    /// Counts one move the player made (not demo moves). Saved locally; synced with the next solve.
    func recordMove() {
        totalMoves += 1
        defaults.set(totalMoves, forKey: Self.movesKey)
    }

    func recordCompletion(_ level: Level, stars earned: Int) {
        totalSolves += 1
        defaults.set(totalSolves, forKey: Self.solvesKey)
        if level.isEndless {
            endlessSolved += 1
            defaults.set(endlessSolved, forKey: Self.endlessKey)
        } else if level.isDaily {
            dailyCompleted.insert(String(level.id.dropFirst(LevelGenerator.dailyIDPrefix.count)))
            defaults.set(Array(dailyCompleted), forKey: Self.dailyKey)
        } else {
            stars[level.id] = max(stars[level.id] ?? 0, earned)
            ProgressStore.save(stars, to: defaults)
        }
        pushToCloud()
        reportGameCenter()
    }

    /// Opens level 1-1 with the tutorial, from anywhere.
    func replayTutorial() {
        tutorialRequested = true
        path = [.game(levelID: TutorialStep.levelID)]
    }

    func resetProgress() {
        wipeLocalProgress()
        // Tell other devices: anything recorded before now is gone.
        let now = Date().timeIntervalSince1970
        defaults.set(now, forKey: CloudKey.lastResetSeen)
        NSUbiquitousKeyValueStore.default.set(now, forKey: CloudKey.resetAt)
        pushToCloud()
    }

    private func wipeLocalProgress() {
        totalMoves = 0
        totalSolves = 0
        endlessSolved = 0
        defaults.removeObject(forKey: Self.endlessKey)
        defaults.removeObject(forKey: Self.movesKey)
        defaults.removeObject(forKey: Self.solvesKey)
        stars = [:]
        ProgressStore.save(stars, to: defaults)
        dailyCompleted = []
        defaults.removeObject(forKey: Self.dailyKey)
        defaults.removeObject(forKey: TutorialStep.doneKey)
        // Also forget the saved camera views.
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(SceneController.cameraKeyPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    /// Opens a level, or the store when it is behind the paywall.
    func open(_ level: Level) {
        switch lockState(level) {
        case .unlocked: path.append(.game(levelID: level.id))
        case .needsPurchase: showStore = true
        case .needsPrevious: break
        }
    }
}

/// Progress lives only on this device (UserDefaults) - no account, no server.
enum ProgressStore {
    static let key = "progress.v1"

    static func load(from d: UserDefaults) -> [String: Int] {
        guard let data = d.data(forKey: key),
              let s = try? JSONDecoder().decode([String: Int].self, from: data) else { return [:] }
        return s
    }

    static func save(_ s: [String: Int], to d: UserDefaults) {
        if let data = try? JSONEncoder().encode(s) { d.set(data, forKey: key) }
    }
}

extension Level {
    var isDaily: Bool { id.hasPrefix(LevelGenerator.dailyIDPrefix) }
    var isEndless: Bool { id.hasPrefix(LevelGenerator.endlessIDPrefix) }

    /// From an id like "endless-1-12345".
    var endlessDifficulty: LevelGenerator.Difficulty? {
        guard isEndless else { return nil }
        let rest = id.dropFirst(LevelGenerator.endlessIDPrefix.count)
        return rest.split(separator: "-").first.flatMap { Int($0) }.flatMap(LevelGenerator.Difficulty.init(rawValue:))
    }
}

extension LevelGenerator.Difficulty {
    var title: String {
        switch self {
        case .relaxed: String(localized: "Relaxed")
        case .tricky: String(localized: "Tricky")
        case .expert: String(localized: "Expert")
        }
    }

    var summary: String {
        switch self {
        case .relaxed: String(localized: "Short puzzles to unwind")
        case .tricky: String(localized: "More pieces, more turns")
        case .expert: String(localized: "Two walls and moving suns")
        }
    }
}

// MARK: - iCloud sync

/// Progress follows the player's Apple Account through iCloud key-value storage.
/// Merging never loses progress: best stars per level win and solved dailies are combined.
/// A "Reset Progress" on any device is passed on with a timestamp so the others reset too.
extension AppModel {
    enum CloudKey {
        static let stars = "cloud.stars"
        static let daily = "cloud.daily"
        static let tutorialDone = "cloud.tutorialDone"
        static let resetAt = "cloud.resetAt"
        static let totalMoves = "cloud.totalMoves"
        static let totalSolves = "cloud.totalSolves"
        static let endlessSolved = "cloud.endlessSolved"
        /// Local only: the last reset time this device has applied.
        static let lastResetSeen = "sync.lastResetSeen"
    }

    fileprivate func startCloudSync() {
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                               object: NSUbiquitousKeyValueStore.default, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.mergeFromCloud() }
        }
        NSUbiquitousKeyValueStore.default.synchronize()
        mergeFromCloud()
    }

    func mergeFromCloud() {
        let kv = NSUbiquitousKeyValueStore.default

        // A reset made on another device since we last looked.
        let lastSeen = defaults.object(forKey: CloudKey.lastResetSeen) as? Double
        switch ProgressMerge.reset(remoteResetAt: kv.double(forKey: CloudKey.resetAt), lastSeen: lastSeen) {
        case .none: break
        case let .adopt(time):
            defaults.set(time, forKey: CloudKey.lastResetSeen)
        case let .wipe(time):
            wipeLocalProgress()
            defaults.set(time, forKey: CloudKey.lastResetSeen)
        }

        var merged = stars
        if let data = kv.data(forKey: CloudKey.stars),
           let remote = try? JSONDecoder().decode([String: Int].self, from: data) {
            merged = ProgressMerge.stars(local: stars, remote: remote)
        }
        if merged != stars {
            stars = merged
            ProgressStore.save(stars, to: defaults)
        }

        let days = dailyCompleted.union(kv.array(forKey: CloudKey.daily) as? [String] ?? [])
        if days != dailyCompleted {
            dailyCompleted = days
            defaults.set(Array(days), forKey: Self.dailyKey)
        }

        // Lifetime counters: the larger value wins (each device only ever adds).
        let moves = ProgressMerge.counter(local: totalMoves, remote: Int(kv.longLong(forKey: CloudKey.totalMoves)))
        if moves != totalMoves { totalMoves = moves; defaults.set(moves, forKey: Self.movesKey) }
        let solves = ProgressMerge.counter(local: totalSolves, remote: Int(kv.longLong(forKey: CloudKey.totalSolves)))
        if solves != totalSolves { totalSolves = solves; defaults.set(solves, forKey: Self.solvesKey) }
        let endless = ProgressMerge.counter(local: endlessSolved, remote: Int(kv.longLong(forKey: CloudKey.endlessSolved)))
        if endless != endlessSolved { endlessSolved = endless; defaults.set(endless, forKey: Self.endlessKey) }

        if kv.bool(forKey: CloudKey.tutorialDone) {
            defaults.set(true, forKey: TutorialStep.doneKey)
        }
        pushToCloud()
    }

    /// Writes local progress to iCloud (cheap; the system batches uploads).
    func pushToCloud() {
        let kv = NSUbiquitousKeyValueStore.default
        if let data = try? JSONEncoder().encode(stars) { kv.set(data, forKey: CloudKey.stars) }
        kv.set(Array(dailyCompleted).sorted(), forKey: CloudKey.daily)
        kv.set(Int64(totalMoves), forKey: CloudKey.totalMoves)
        kv.set(Int64(totalSolves), forKey: CloudKey.totalSolves)
        kv.set(Int64(endlessSolved), forKey: CloudKey.endlessSolved)
        kv.set(defaults.bool(forKey: TutorialStep.doneKey), forKey: CloudKey.tutorialDone)
        updateWidget()
        rescheduleReminders()
    }

    func rescheduleReminders() {
        Reminders.reschedule(solvedToday: dailySolvedToday, streak: dailyStreak)
    }

    func reportGameCenter() {
        GameCenter.shared.report(stars: stars, levels: levels, streak: dailyStreak)
    }

    // MARK: - Widget

    /// Shared with the widget extension through the App Group.
    enum WidgetKey {
        static let suite = "group.com.sunilgohel.shadowarchitect"
        static let streak = "widget.streak"
        static let lastSolvedDay = "widget.lastSolvedDay"
        static let dailyAvailable = "widget.dailyAvailable"
        static let aliveThrough = "widget.streakAliveThrough"
    }

    /// Writes the daily summary the widget shows and asks iOS to redraw it.
    func updateWidget() {
        guard let shared = UserDefaults(suiteName: WidgetKey.suite) else { return }
        shared.set(dailyStreak, forKey: WidgetKey.streak)
        shared.set(dailyCompleted.max(), forKey: WidgetKey.lastSolvedDay) // "yyyy-MM-dd" sorts by date
        shared.set(dailyAvailable, forKey: WidgetKey.dailyAvailable)
        shared.set(streakInfo.aliveThrough, forKey: WidgetKey.aliveThrough)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Handles shadowarchitect://daily (from the widget).
    func handle(url: URL) {
        guard url.scheme == "shadowarchitect", url.host == "daily" else { return }
        showStore = false
        path = dailyAvailable ? [.daily(day: todayKey)] : []
    }
}

// MARK: - Stats

extension AppModel {
    struct Stats {
        var levelsSolved: Int
        var levelsTotal: Int
        var stars: Int
        var maxStars: Int
        /// Levels with three stars (solved in par moves or fewer).
        var atPar: Int
        /// World numbers where every level has three stars.
        var perfectWorlds: [Int]
        var currentStreak: Int
        var bestStreak: Int
        var dailiesSolved: Int
        var totalMoves: Int
        var totalSolves: Int
        var endlessSolved: Int
        var perWorld: [(world: WorldInfo, solved: Int, total: Int, stars: Int)]
    }

    var stats: Stats {
        let perWorld = LevelCatalog.worlds.map { w in
            let ls = levels(inWorld: w.number)
            return (w, ls.filter { stars[$0.id] != nil }.count, ls.count, ls.compactMap { stars[$0.id] }.reduce(0, +))
        }
        let summary = ProgressSummary(levels: levels, stars: stars)
        let current = dailyStreak
        return Stats(levelsSolved: summary.levelsSolved, levelsTotal: levels.count, stars: summary.totalStars, maxStars: maxStars,
                     atPar: summary.atPar, perfectWorlds: summary.perfectWorlds,
                     currentStreak: current,
                     bestStreak: max(current, DailyStreak.longest(solvedDays: dailyCompleted)),
                     dailiesSolved: dailyCompleted.count, totalMoves: totalMoves, totalSolves: totalSolves,
                     endlessSolved: endlessSolved,
                     perWorld: perWorld)
    }
}
