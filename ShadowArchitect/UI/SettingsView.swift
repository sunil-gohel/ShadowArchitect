import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(StoreManager.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Feedback.soundKey) private var sound = true
    @AppStorage(Feedback.hapticsKey) private var haptics = true
    @AppStorage(AppearanceSetting.key) private var appearance = AppearanceSetting.system
    @AppStorage(Reminders.enabledKey) private var reminderOn = false
    @AppStorage(Reminders.minutesKey) private var reminderMinutes = Reminders.defaultMinutes
    @State private var notificationsDenied = false

    /// The reminder time as a Date for the picker (only hour and minute matter).
    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(byAdding: .minute, value: reminderMinutes, to: Calendar.current.startOfDay(for: .now))!
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            reminderMinutes = (c.hour ?? 19) * 60 + (c.minute ?? 0)
            app.rescheduleReminders()
        }
    }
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
                Section {
                    Toggle("Daily Puzzle Reminder", isOn: $reminderOn)
                        .onChange(of: reminderOn) { _, on in
                            Task {
                                if on, !(await Reminders.requestPermission()) {
                                    reminderOn = false
                                    notificationsDenied = true
                                }
                                app.rescheduleReminders()
                            }
                        }
                    if reminderOn {
                        DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("Reminder")
                } footer: {
                    Text("A notification when a new puzzle is ready. Skipped on days you've already played.")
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
                    NavigationLink("Acknowledgments") { AcknowledgmentsView() }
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
            .alert("Notifications Are Off", isPresented: $notificationsDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("To get reminders, allow notifications for Shadow Architect in the Settings app.")
            }
            .confirmationDialog("Reset all progress?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset Progress", role: .destructive) { app.resetProgress() }
            } message: {
                Text("Your stars, completed levels, daily streak and saved camera views will be erased on this device — and, if iCloud is on, on all your other devices signed in to the same Apple Account. This can't be undone. Purchases are not affected.")
            }
            .alert("Store", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
                Button("OK") { store.message = nil }
            } message: {
                Text(store.message ?? "")
            }
        }
    }
}

/// Licenses for third-party resources bundled with the app.
private struct AcknowledgmentsView: View {
    private var fontLicense: String {
        Bundle.main.url(forResource: "Righteous-OFL", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Righteous font")
                    .font(.headline)
                Text("Used for titles. Copyright (c) 2011 Brian J. Bonislawsky DBA Astigmatic (AOETI). Licensed under the SIL Open Font License, Version 1.1.")
                    .font(.subheadline)
                Text(fontLicense)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .padding()
        }
        .navigationTitle("Acknowledgments")
        .navigationBarTitleDisplayMode(.inline)
    }
}
