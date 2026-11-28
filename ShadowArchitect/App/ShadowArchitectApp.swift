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
                .tint(Theme.accent)
        }
    }
}

enum Route: Hashable {
    case levels
    case game(levelID: String)
    case daily(day: String)
}

struct RootView: View {
    @Environment(AppModel.self) private var model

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
                    }
                }
        }
        .sheet(isPresented: $model.showStore) {
            StoreView()
        }
        .onOpenURL { model.handle(url: $0) }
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
