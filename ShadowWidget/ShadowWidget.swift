import SwiftUI
import WidgetKit

// Home screen / lock screen widget for the daily puzzle: streak and whether today's is done.
// The app writes a tiny summary into the shared App Group (see WidgetBridge in the app).

private enum Shared {
    static var suite: UserDefaults? { UserDefaults(suiteName: "group.com.sunilgohel.shadowarchitect") }
    static let streakKey = "widget.streak"
    static let lastSolvedKey = "widget.lastSolvedDay"
    static let availableKey = "widget.dailyAvailable"
    static let aliveThroughKey = "widget.streakAliveThrough"
}

private let paper = Color(red: 0.98, green: 0.95, blue: 0.90)
private let ink = Color(red: 0.16, green: 0.15, blue: 0.22)
private let accent = Color(red: 0.96, green: 0.55, blue: 0.26)

struct DailyEntry: TimelineEntry {
    let date: Date
    let streak: Int
    let solvedToday: Bool
    let available: Bool
    let nextPuzzle: Date
}

struct DailyProvider: TimelineProvider {
    func placeholder(in context: Context) -> DailyEntry {
        DailyEntry(date: .now, streak: 4, solvedToday: false, available: true, nextPuzzle: Self.nextMidnight(after: .now))
    }

    func getSnapshot(in context: Context, completion: @escaping (DailyEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DailyEntry>) -> Void) {
        // Now, and again at midnight when a new puzzle appears.
        let now = Date.now
        let midnight = Self.nextMidnight(after: now)
        completion(Timeline(entries: [entry(at: now), entry(at: midnight)], policy: .after(midnight.addingTimeInterval(60))))
    }

    private func entry(at date: Date) -> DailyEntry {
        let d = Shared.suite
        let last = d?.string(forKey: Shared.lastSolvedKey)
        let today = Self.dayKey(date)
        // The stored streak still counts until the last day it survives without playing
        // (the app works this out, including the once-a-week missed-day protection). "yyyy-MM-dd" compares by date.
        let aliveThrough = d?.string(forKey: Shared.aliveThroughKey) ?? ""
        let streak = today <= aliveThrough ? (d?.integer(forKey: Shared.streakKey) ?? 0) : 0
        return DailyEntry(date: date, streak: streak, solvedToday: last == today,
                          available: d?.bool(forKey: Shared.availableKey) ?? false,
                          nextPuzzle: Self.nextMidnight(after: date))
    }

    static func nextMidnight(after date: Date) -> Date {
        let cal = Calendar.current
        return cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: date))!
    }

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

struct DailyWidgetView: View {
    let entry: DailyEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryRectangular: rectangular
        case .accessoryCircular: circular
        default: small
        }
    }

    private var status: Text {
        if !entry.available { return Text("Finish 3 levels to unlock") }
        if entry.solvedToday { return Text("Next in \(entry.nextPuzzle, style: .relative)") }
        return Text("Today's puzzle is ready")
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: entry.solvedToday ? "checkmark.circle.fill" : "calendar")
                    .foregroundStyle(entry.solvedToday ? .green : accent)
                Text("Daily Puzzle")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "flame.fill").foregroundStyle(accent)
                Text("\(entry.streak)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
            }
            Text("day streak")
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(ink.opacity(0.6))
            status
                .font(.system(.caption2, design: .rounded, weight: .medium))
                .foregroundStyle(ink.opacity(0.75))
                .lineLimit(2)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(paper, for: .widget)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Daily Puzzle", systemImage: entry.solvedToday ? "checkmark.circle" : "calendar")
                .font(.headline)
            Text("🔥 \(entry.streak)-day streak")
            status.font(.caption)
        }
        .containerBackground(.clear, for: .widget)
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: entry.solvedToday ? "checkmark" : "flame.fill")
                Text("\(entry.streak)").font(.headline)
            }
        }
        .containerBackground(.clear, for: .widget)
    }
}

struct DailyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DailyPuzzle", provider: DailyProvider()) { entry in
            DailyWidgetView(entry: entry)
                .widgetURL(URL(string: "shadowarchitect://daily"))
        }
        .configurationDisplayName("Daily Puzzle")
        .description("Your daily streak, and whether today's puzzle is done.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

@main
struct ShadowWidgetBundle: WidgetBundle {
    var body: some Widget {
        DailyWidget()
    }
}
