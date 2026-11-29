import Foundation
import ShadowCore

/// Spoiler-free share text for a solved daily puzzle, e.g.
///
///     Shadow Architect · Daily Nov 28
///     ⭐⭐⭐ 7 moves (par 6)
///     🔥 4-day streak
///
///     ⬛⬜⬜
///     ⬛⬛⬛
/// Links to the app's App Store page.
enum AppLinks {
    /// The numeric Apple ID from App Store Connect (App Information → Apple ID), e.g. "6739012345".
    /// Leave nil until the app is listed; share texts then skip the link.
    static let appStoreID: String? = nil

    static var appStoreURL: URL? {
        appStoreID.flatMap { URL(string: "https://apps.apple.com/app/id\($0)") }
    }
}

enum DailyShare {
    static func text(level: Level, moves: Int, stars: Int, streak: Int) -> String {
        var lines = [String(localized: "Shadow Architect · Daily \(dateLabel(level))")]
        lines.append(String(repeating: "⭐", count: stars) + String(repeating: "☆", count: max(0, 3 - stars))
                     + " " + String(localized: "\(moves) moves (par \(level.par))"))
        if streak > 0 {
            lines.append(String(localized: "🔥 \(streak)-day streak"))
        }
        // The target shadow is shown to everyone who opens the puzzle, so it doesn't give the solution away.
        if let target = level.targetMasks().first {
            let grid = target.cellRows(mirrored: level.lights.first?.wall == .left)
            if !grid.isEmpty { lines.append("") ; lines += grid }
        }
        if let url = AppLinks.appStoreURL {
            lines.append("")
            lines.append(url.absoluteString)
        }
        return lines.joined(separator: "\n")
    }

    /// "Nov 28" from an id like "daily-2026-11-28".
    private static func dateLabel(_ level: Level) -> String {
        let key = String(level.id.dropFirst(LevelGenerator.dailyIDPrefix.count))
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return key }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}
