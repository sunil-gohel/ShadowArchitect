import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(StoreManager.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Feedback.soundKey) private var sound = true
    @AppStorage(Feedback.hapticsKey) private var haptics = true
    @AppStorage(AppearanceSetting.key) private var appearance = AppearanceSetting.system
    @State private var confirmReset = false

    /// Served by GitHub Pages from docs/privacy.html (required by App Review). Keep this page online.
    static let privacyPolicyURL = URL(string: "https://sunil-gohel.github.io/ShadowArchitect/privacy.html")!

    var body: some View {
        NavigationStack {
            Form {
                Section("Display") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppearanceSetting.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section("Feedback") {
                    Toggle("Sound Effects", isOn: $sound)
                    Toggle("Haptics", isOn: $haptics)
                }
                Section("Game Center") {
                    Button {
                        dismiss()
                        GameCenter.shared.openDashboard()
                    } label: {
                        Label("Achievements & Leaderboards", systemImage: "trophy")
                    }
                    .disabled(!GameCenter.shared.isAuthenticated)
                    if !GameCenter.shared.isAuthenticated {
                        Text("Sign in to Game Center in the Settings app to earn achievements.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Help") {
                    Button {
                        dismiss()
                        app.replayTutorial()
                    } label: {
                        Label("Replay Tutorial", systemImage: "graduationcap")
                    }
                }
                Section("Purchases") {
                    if store.isPurchased {
                        Label("Full game unlocked", systemImage: "checkmark.circle.fill")
                    } else {
                        Button("Unlock Full Game") {
                            dismiss()
                            app.showStore = true
                        }
                    }
                    Button("Restore Purchases") { Task { await store.restore() } }
                        .disabled(store.isBusy)
                }
                Section("Progress") {
                    Button("Reset Progress", role: .destructive) { confirmReset = true }
                }
                Section("About") {
                    Link("Privacy Policy", destination: Self.privacyPolicyURL)
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Text("Shadow Architect collects no personal data. Your progress is stored on this device and, if iCloud is on, in your own iCloud account so it follows you to your other devices.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Reset all progress?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset Progress", role: .destructive) { app.resetProgress() }
            } message: {
                Text("Stars and completed levels will be erased. Purchases are not affected.")
            }
            .alert("Store", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
                Button("OK") { store.message = nil }
            } message: {
                Text(store.message ?? "")
            }
        }
    }
}
