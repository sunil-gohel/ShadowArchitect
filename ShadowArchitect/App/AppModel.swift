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

    /// Best star count per completed level id.
    private(set) var stars: [String: Int]

    init(defaults: UserDefaults = .standard) {
        self.levels = (try? LevelCatalog.loadBundled()) ?? []
        self.store = StoreManager()
        self.defaults = defaults
        self.stars = ProgressStore.load(from: defaults)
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

    func next(after level: Level) -> Level? { levels.first { $0.number == level.number + 1 } }

    /// The first unlocked level the player has not finished yet (or the last one).
    var continueLevel: Level? {
        levels.first { stars[$0.id] == nil && lockState($0) == .unlocked } ?? levels.last { lockState($0) == .unlocked }
    }

    func recordCompletion(_ level: Level, stars earned: Int) {
        stars[level.id] = max(stars[level.id] ?? 0, earned)
        ProgressStore.save(stars, to: defaults)
    }

    func resetProgress() {
        stars = [:]
        ProgressStore.save(stars, to: defaults)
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
