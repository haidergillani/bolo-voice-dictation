import AppKit
import MurmurCore
import SwiftUI

enum SettingsTab: String, Hashable {
    case setup, general, vocabulary, styles, history
}

final class SettingsRouter: ObservableObject {
    static let shared = SettingsRouter()
    @Published var tab: SettingsTab = .general
}

struct SettingsView: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var router = SettingsRouter.shared

    var body: some View {
        TabView(selection: $router.tab) {
            SetupView(controller: controller)
                .tabItem { Label("Setup", systemImage: "checkmark.shield") }
                .tag(SettingsTab.setup)
            GeneralView(transcriber: controller.transcriber)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            VocabularyView()
                .tabItem { Label("Vocabulary", systemImage: "character.book.closed") }
                .tag(SettingsTab.vocabulary)
            StylesView()
                .tabItem { Label("Styles", systemImage: "textformat") }
                .tag(SettingsTab.styles)
            HistoryView()
                .tabItem { Label("History", systemImage: "clock") }
                .tag(SettingsTab.history)
        }
        .frame(width: 560, height: 500)
        .padding(.top, 8)
    }
}

// MARK: - Setup

struct SetupView: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings = AppSettings.shared
    @State private var tick = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let _ = tick
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Welcome to Murmur").font(.title2.bold())
                Text("Hold \(settings.hotkey.label), talk, let go. Your words appear wherever your cursor is. Everything runs on this Mac.")
                    .foregroundStyle(.secondary)

                PermissionRow(
                    title: "Microphone",
                    detail: "To hear you while you hold the key.",
                    granted: Permissions.microphone == .authorized,
                    action: {
                        if Permissions.microphone == .notDetermined {
                            Permissions.requestMicrophone { _ in tick += 1 }
                        } else {
                            Permissions.openSettings("Privacy_Microphone")
                        }
                    }
                )
                PermissionRow(
                    title: "Input Monitoring",
                    detail: "To notice when you hold the \(settings.hotkey.label) key.",
                    granted: Permissions.inputMonitoring && controller.hotkeyActive,
                    action: {
                        Permissions.requestInputMonitoring()
                        if !controller.startHotkey() { Permissions.openSettings("Privacy_ListenEvent") }
                    }
                )
                PermissionRow(
                    title: "Accessibility",
                    detail: "To type the text into the app you're using.",
                    granted: Permissions.accessibility,
                    action: {
                        Permissions.promptAccessibility()
                        Permissions.openSettings("Privacy_Accessibility")
                    }
                )

                if settings.hotkey == .fn {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("One more thing for the fn key", systemImage: "globe").font(.headline)
                            Text("In System Settings → Keyboard, set “Press 🌐 key to” to “Do Nothing”, so macOS doesn't open the emoji picker or its own dictation when you hold fn.")
                                .foregroundStyle(.secondary)
                            Button("Open Keyboard Settings") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    }
                }

                GroupBox {
                    HStack {
                        Image(systemName: controller.transcriber.isReady ? "checkmark.circle.fill" : "arrow.down.circle")
                            .foregroundStyle(controller.transcriber.isReady ? Color.green : Color.secondary)
                        VStack(alignment: .leading) {
                            Text("Speech model").font(.headline)
                            Text(controller.transcriber.state.label).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(4)
                }

                Text("After granting Input Monitoring or Accessibility, macOS sometimes needs Murmur to be restarted.")
                    .font(.footnote).foregroundStyle(.secondary)

                HStack {
                    Button("Restart Murmur") { relaunch() }
                    Spacer()
                    Button("Done") {
                        settings.hasCompletedOnboarding = true
                        NSApp.keyWindow?.close()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
        .onReceive(timer) { _ in
            if !controller.hotkeyActive, Permissions.inputMonitoring { controller.startHotkey() }
            tick += 1
        }
    }

    private func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.6; open \"\(path)\""]
        try? task.run()
        NSApp.terminate(nil)
    }
}

struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(granted ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted { Button("Grant…", action: action) }
        }
    }
}

// MARK: - General

struct GeneralView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var transcriber: Transcriber
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    static let languages: [(String, String)] = [
        ("en", "English"), ("auto", "Detect automatically"), ("es", "Spanish"), ("fr", "French"), ("de", "German"),
        ("it", "Italian"), ("pt", "Portuguese"), ("nl", "Dutch"), ("hi", "Hindi"), ("ur", "Urdu"), ("ar", "Arabic"),
        ("zh", "Chinese"), ("ja", "Japanese"), ("ko", "Korean"), ("ru", "Russian"), ("tr", "Turkish"),
    ]

    var body: some View {
        Form {
            Section {
                Picker("Hold to talk", selection: $settings.hotkey) {
                    ForEach(HotkeyChoice.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Play start and stop sounds", isOn: $settings.playSounds)
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in LaunchAtLogin.set(on) }
            }
            Section("Speech model") {
                Picker("Model", selection: $settings.model) {
                    ForEach(WhisperModelOption.all) { Text($0.name).tag($0.id) }
                }
                if let option = WhisperModelOption.all.first(where: { $0.id == settings.model }) {
                    Text(option.detail).font(.footnote).foregroundStyle(.secondary)
                }
                Picker("Language", selection: $settings.language) {
                    ForEach(Self.languages, id: \.0) { Text($0.1).tag($0.0) }
                }
                if settings.language != "en", settings.model.hasSuffix(".en") {
                    Text("English-only models can't do other languages. Pick the Best model.")
                        .font(.footnote).foregroundStyle(.orange)
                }
                LabeledContent("Status", value: transcriber.state.label)
            }
            Section("Cleanup") {
                Toggle("Turn “first, second, third” into lists", isOn: $settings.formatLists)
                Toggle("Treat “send it” at the end like “press enter”", isOn: $settings.sendPhraseIsEnter)
                Toggle("Learn names when I fix them", isOn: $settings.learnFromEdits)
                Toggle("Polish with Apple Intelligence (on-device)", isOn: $settings.polishWithAppleIntelligence)
                if settings.polishWithAppleIntelligence, !Polisher.isAvailable {
                    Text(Polisher.unavailableReason + " Murmur uses its built-in rules instead.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Vocabulary

struct VocabularyView: View {
    @ObservedObject var store = VocabularyStore.shared
    @State private var newTerm = ""
    @State private var heard = ""
    @State private var written = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Names and words Murmur should spell your way. They're also used to prime Whisper, so it hears them right.")
                .foregroundStyle(.secondary)
            HStack {
                TextField("Add a name or term, e.g. Dayoung", text: $newTerm)
                    .onSubmit(addTerm)
                Button("Add", action: addTerm).disabled(newTerm.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            List {
                Section("Words (\(store.vocabulary.terms.count))") {
                    ForEach(store.vocabulary.terms.reversed(), id: \.self) { term in
                        HStack {
                            Text(term)
                            Spacer()
                            Button { store.remove(term) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                        }
                    }
                }
                Section("Fixes (heard → written)") {
                    ForEach(store.vocabulary.replacements.sorted(by: { $0.key < $1.key }), id: \.key) { pair in
                        HStack {
                            Text(pair.key).foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            Text(pair.value)
                            Spacer()
                            Button { store.removeReplacement(pair.key) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                        }
                    }
                    HStack {
                        TextField("heard", text: $heard)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        TextField("written", text: $written)
                        Button("Add") {
                            store.addReplacement(heard: heard, written: written)
                            heard = ""; written = ""
                        }
                        .disabled(heard.isEmpty || written.isEmpty)
                    }
                }
            }
        }
        .padding(16)
    }

    private func addTerm() {
        store.add(newTerm)
        newTerm = ""
    }
}

// MARK: - Styles

struct StylesView: View {
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        Form {
            Section {
                Text("Murmur adapts to the app you're in: casual in chats, proper in email, plain in code editors. Browsers are matched by tab title (Gmail, Slack, WhatsApp…).")
                    .foregroundStyle(.secondary)
                Toggle("In chats, start messages lowercase", isOn: $settings.casualLowercase)
            }
            Section("Your overrides") {
                if settings.styleOverrides.isEmpty {
                    Text("None yet. Add the app you're using below.").foregroundStyle(.secondary)
                }
                ForEach(settings.styleOverrides.keys.sorted(), id: \.self) { bundleID in
                    HStack {
                        Text(appName(bundleID))
                        Spacer()
                        Picker("", selection: Binding(
                            get: { settings.styleOverrides[bundleID] ?? .standard },
                            set: { settings.styleOverrides[bundleID] = $0 }
                        )) {
                            ForEach(WritingStyle.allCases) { Text($0.label).tag($0) }
                        }
                        .frame(width: 130)
                        Button { settings.styleOverrides[bundleID] = nil } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                Menu("Add an open app…") {
                    ForEach(runningApps(), id: \.0) { app in
                        Button(app.1) { settings.styleOverrides[app.0] = .standard }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func runningApps() -> [(String, String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .filter { settings.styleOverrides[$0.0] == nil }
            .sorted { $0.1 < $1.1 }
    }

    private func appName(_ bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }
}

// MARK: - History

struct HistoryView: View {
    @ObservedObject var history = History.shared

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Your last 20 dictations. Kept in memory only; gone when Murmur quits.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { history.clear() }.disabled(history.entries.isEmpty)
            }
            List(history.entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.text).textSelection(.enabled)
                    Text("\(entry.app ?? "Unknown app") · \(entry.style.label) · \(entry.date.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(16)
    }
}
