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
                    }
                }
        }
        .sheet(isPresented: $model.showStore) {
            StoreView()
        }
    }
}
