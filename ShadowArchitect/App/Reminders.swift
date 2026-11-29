import Foundation
import UserNotifications

/// Optional daily-puzzle reminder: a local notification at the time the player picks.
/// Scheduled one by one for the next 7 days (skipping today once it's solved), and refreshed
/// whenever progress changes or the app opens. No server, nothing leaves the device.
@MainActor
enum Reminders {
    static let enabledKey = "reminder.enabled"
    /// Minutes after midnight; default 7:00 PM.
    static let minutesKey = "reminder.minutes"
    static let defaultMinutes = 19 * 60
    private static let daysAhead = 7

    /// Called when the player taps a reminder (opens today's puzzle).
    static var onOpen: (() -> Void)?
    private static let delegate = ReminderDelegate()

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var minutes: Int {
        UserDefaults.standard.object(forKey: minutesKey) as? Int ?? defaultMinutes
    }

    static func setUp() {
        UNUserNotificationCenter.current().delegate = delegate
    }

    /// Asks for permission; false if the player declined (now or before).
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func reschedule(solvedToday: Bool, streak: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0..<daysAhead).map(identifier))
        guard isEnabled else { return }

        let cal = Calendar.current
        let now = Date()
        for offset in 0..<daysAhead {
            if offset == 0 && solvedToday { continue }
            let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now))!
            guard let fire = cal.date(byAdding: .minute, value: minutes, to: day), fire > now else { continue }

            let content = UNMutableNotificationContent()
            content.title = String(localized: "Today's puzzle is ready")
            content.body = streak > 0 && offset <= 1
                ? String(localized: "Keep your \(streak)-day streak going 🔥")
                : String(localized: "A new shadow puzzle is waiting for you.")
            content.sound = .default
            let parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            center.add(UNNotificationRequest(identifier: identifier(offset), content: content, trigger: trigger))
        }
    }

    private static func identifier(_ offset: Int) -> String { "daily-reminder-\(offset)" }
}

private final class ReminderDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        await MainActor.run { Reminders.onOpen?() }
    }

    /// Show the banner even if the app is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
