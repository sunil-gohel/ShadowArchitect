import ShadowCore
import SwiftUI

@main
struct ShadowArchitectApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.store)
                .tint(Theme.accentText)
        }
        .commands { PuzzleCommands() }
    }
}

enum Route: Hashable {
    case levels
    case game(levelID: String)
    case daily(day: String)
    case endless(difficulty: Int, seed: UInt64)
}

/// The player's choice in Settings → Appearance.
enum AppearanceSetting: String, CaseIterable, Identifiable {
    case system, light, dark
    static let key = "settings.appearance"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Applies the Appearance setting. Each sheet is its own presentation, so sheets need it too.
private struct AppAppearance: ViewModifier {
    @AppStorage(AppearanceSetting.key) private var appearance = AppearanceSetting.system
    func body(content: Content) -> some View {
        content.preferredColorScheme(appearance.colorScheme)
    }
}

extension View {
    func appAppearance() -> some View { modifier(AppAppearance()) }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            HomeView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .levels:
                        LevelSelectView()
                    case let .game(id):
                        if let level = model.level(id: id) {
                            GameView(level: level)
                                .id(id)
                        }
                    case let .daily(day):
                        DailyGameView(day: day)
                    case let .endless(difficulty, seed):
                        EndlessGameView(difficulty: LevelGenerator.Difficulty(rawValue: difficulty) ?? .relaxed, seed: seed)
                    }
                }
        }
        .sheet(isPresented: $model.showStore) {
            StoreView().appAppearance()
        }
        .onOpenURL { model.handle(url: $0) }
        .appAppearance()
        .task {
            GameCenter.shared.onAuthenticated = { [model] in
                model.reportGameCenter()
                // Show the access point if we're on the home screen.
                GameCenter.shared.showAccessPoint(model.path.isEmpty)
            }
            GameCenter.shared.authenticate()
            Reminders.setUp()
            Reminders.onOpen = { [model] in model.handle(url: URL(string: "shadowarchitect://daily")!) }
            model.rescheduleReminders()
        }
        .onChange(of: scenePhase) { _, phase in
            // Keep a full week of reminders queued, and drop today's once it's solved.
            if phase == .active { model.rescheduleReminders() }
        }
        .onChange(of: model.path.isEmpty) { _, onHome in GameCenter.shared.showAccessPoint(onHome) }
    }
}

/// Generates the day's puzzle, then shows it.
struct DailyGameView: View {
    let day: String
    @Environment(AppModel.self) private var model
    @State private var level: Level?
    @State private var failed = false

    var body: some View {
        Group {
            if let level {
                GameView(level: level).id(level.id)
            } else if failed {
                ContentUnavailableView("Daily puzzle unavailable", systemImage: "calendar.badge.exclamationmark",
                                       description: Text("Today's puzzle couldn't be created. Please try again later."))
            } else {
                ProgressView("Building today's puzzle…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .task {
            level = await model.dailyLevel(for: day)
            failed = level == nil
        }
    }
}

/// Generates an endless-mode puzzle, then shows it.
struct EndlessGameView: View {
    let difficulty: LevelGenerator.Difficulty
    let seed: UInt64
    @State private var level: Level?
    @State private var failed = false

    var body: some View {
        Group {
            if let level {
                GameView(level: level).id(level.id)
            } else if failed {
                ContentUnavailableView("Puzzle unavailable", systemImage: "infinity",
                                       description: Text("A new puzzle couldn't be created. Go back and try again."))
            } else {
                ProgressView("Building a new puzzle…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .task(id: seed) {
            let (d, s) = (difficulty, seed)
            level = await Task.detached(priority: .userInitiated) { LevelGenerator.endless(seed: s, difficulty: d) }.value
            failed = level == nil
        }
    }
}
