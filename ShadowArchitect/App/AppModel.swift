import Foundation
import Observation
import ShadowCore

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

    init(defaults: UserDefaults = .standard) {
        self.levels = (try? LevelCatalog.loadBundled()) ?? []
        self.store = StoreManager()
        self.defaults = defaults
        self.stars = ProgressStore.load(from: defaults)
        self.dailyCompleted = Set(defaults.stringArray(forKey: Self.dailyKey) ?? [])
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
        guard !level.isDaily else { return nil }
        return levels.first { $0.number == level.number + 1 }
    }

    // MARK: - Daily puzzle

    /// The daily puzzle appears once the tutorial levels are done.
    var dailyAvailable: Bool { completedIDs.count >= 3 }

    /// Today's date as "2026-11-28" in the player's calendar.
    var todayKey: String { Self.dayKey(Date()) }
    var dailySolvedToday: Bool { dailyCompleted.contains(todayKey) }

    /// Consecutive days solved, counting back from today (or from yesterday if today is still open).
    var dailyStreak: Int {
        let cal = Calendar.current
        var day = Date()
        if !dailyCompleted.contains(Self.dayKey(day)) {
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        var streak = 0
        while dailyCompleted.contains(Self.dayKey(day)) {
            streak += 1
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        return streak
    }

    /// "6h 12m", "12m" or "under a minute" until the next daily puzzle (local midnight).
    static func timeUntilNextDaily(from now: Date = Date()) -> String {
        let cal = Calendar.current
        let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        let minutes = Int(midnight.timeIntervalSince(now) / 60)
        if minutes < 1 { return "under a minute" }
        let h = minutes / 60, m = minutes % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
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

    func openDaily() {
        path.append(.daily(day: todayKey))
    }

    /// The first unlocked level the player has not finished yet (or the last one).
    var continueLevel: Level? {
        levels.first { stars[$0.id] == nil && lockState($0) == .unlocked } ?? levels.last { lockState($0) == .unlocked }
    }

    func recordCompletion(_ level: Level, stars earned: Int) {
        if level.isDaily {
            dailyCompleted.insert(String(level.id.dropFirst(LevelGenerator.dailyIDPrefix.count)))
            defaults.set(Array(dailyCompleted), forKey: Self.dailyKey)
            return
        }
        stars[level.id] = max(stars[level.id] ?? 0, earned)
        ProgressStore.save(stars, to: defaults)
    }

    /// Opens level 1-1 with the tutorial, from anywhere.
    func replayTutorial() {
        tutorialRequested = true
        path = [.game(levelID: TutorialStep.levelID)]
    }

    func resetProgress() {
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
}
