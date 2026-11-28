import GameKit
import ShadowCore
import UIKit

/// Game Center sign-in, achievements and leaderboards.
/// The IDs below must be created in App Store Connect (Features → Game Center) before they work;
/// until then reports fail quietly and the game is unaffected.
@MainActor
final class GameCenter {
    static let shared = GameCenter()

    enum Leaderboard {
        static let totalStars = "com.sunilgohel.shadowarchitect.stars"
        static let dailyStreak = "com.sunilgohel.shadowarchitect.streak"
    }

    enum Achievement {
        static let prefix = "com.sunilgohel.shadowarchitect."
        static let firstSolve = prefix + "first_solve"
        static let allLevels = prefix + "all_levels"
        static func worldComplete(_ w: Int) -> String { prefix + "world\(w)_complete" }
        static func worldPerfect(_ w: Int) -> String { prefix + "world\(w)_perfect" }
        static func streak(_ days: Int) -> String { prefix + "streak_\(days)" }
        static let streakMilestones = [7, 30]
    }

    private(set) var isAuthenticated = false
    /// Called after sign-in so the app can report progress made while signed out.
    var onAuthenticated: (() -> Void)?

    private let reportedKey = "gc.reportedAchievements"
    private var reported: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: reportedKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: reportedKey) }
    }

    func authenticate() {
        GKLocalPlayer.local.authenticateHandler = { viewController, _ in
            MainActor.assumeIsolated {
                if let viewController {
                    GameCenter.present(viewController)
                    return
                }
                let center = GameCenter.shared
                center.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                if center.isAuthenticated { center.onAuthenticated?() }
            }
        }
    }

    /// The Game Center bubble in a screen corner; shown on the home screen only.
    func showAccessPoint(_ visible: Bool) {
        GKAccessPoint.shared.location = .topLeading
        GKAccessPoint.shared.showHighlights = false
        GKAccessPoint.shared.isActive = visible && isAuthenticated
    }

    func openDashboard() {
        guard isAuthenticated else { return }
        GKAccessPoint.shared.trigger(state: .dashboard) {}
    }

    /// Reports everything the progress implies. Achievements already reported are skipped.
    func report(stars: [String: Int], levels: [Level], streak: Int) {
        guard isAuthenticated else { return }
        var earned: [String] = []
        if !stars.isEmpty { earned.append(Achievement.firstSolve) }
        let worlds = Set(levels.map(\.world)).sorted()
        for w in worlds {
            let inWorld = levels.filter { $0.world == w }
            if inWorld.allSatisfy({ stars[$0.id] != nil }) { earned.append(Achievement.worldComplete(w)) }
            if inWorld.allSatisfy({ stars[$0.id] == 3 }) { earned.append(Achievement.worldPerfect(w)) }
        }
        if !levels.isEmpty, levels.allSatisfy({ stars[$0.id] != nil }) { earned.append(Achievement.allLevels) }
        for days in Achievement.streakMilestones where streak >= days { earned.append(Achievement.streak(days)) }

        let new = earned.filter { !reported.contains($0) }
        let total = stars.values.reduce(0, +)
        Task {
            if !new.isEmpty {
                let achievements = new.map { id in
                    let a = GKAchievement(identifier: id)
                    a.percentComplete = 100
                    a.showsCompletionBanner = true
                    return a
                }
                do {
                    try await GKAchievement.report(achievements)
                    reported.formUnion(new)
                } catch {
                    #if DEBUG
                    print("[GameCenter] Achievement report failed: \(error)")
                    #endif
                }
            }
            try? await GKLeaderboard.submitScore(total, context: 0, player: GKLocalPlayer.local,
                                                 leaderboardIDs: [Leaderboard.totalStars])
            if streak > 0 {
                try? await GKLeaderboard.submitScore(streak, context: 0, player: GKLocalPlayer.local,
                                                     leaderboardIDs: [Leaderboard.dailyStreak])
            }
        }
    }

    private static func present(_ viewController: UIViewController) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        top?.present(viewController, animated: true)
    }
}
