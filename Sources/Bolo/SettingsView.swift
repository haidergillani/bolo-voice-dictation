import AppKit
import BoloCore
import SwiftUI

enum SettingsTab: String, Hashable, CaseIterable, Identifiable {
    case home, shortcut, speech, writing, vocabulary, history, privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .shortcut: return "Talk Key"
        case .speech: return "Speech"
        case .writing: return "Writing"
        case .vocabulary: return "Vocabulary"
        case .history: return "History"
        case .privacy: return "Privacy"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .shortcut: return "keyboard"
        case .speech: return "waveform"
        case .writing: return "text.bubble"
        case .vocabulary: return "character.book.closed"
        case .history: return "clock.arrow.circlepath"
        case .privacy: return "lock.shield"
        }
    }
}

final class SettingsRouter: ObservableObject {
    static let shared = SettingsRouter()
    @Published var tab: SettingsTab = .home
}

struct SettingsView: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var router = SettingsRouter.shared
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(controller: controller, router: router)
                .frame(width: 208)
            Divider()
            ScrollView {
                page
                    .padding(.horizontal, 28)
                    .padding(.top, 34)
                    .padding(.bottom, 28)
                    // Keep lines readable when the window is very wide or full screen.
                    .frame(maxWidth: 860, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 760, idealWidth: 880, maxWidth: .infinity, minHeight: 540, idealHeight: 640, maxHeight: .infinity)
        .tint(Brand.accent)
    }

    @ViewBuilder private var page: some View {
        switch router.tab {
        case .home: HomePage(controller: controller)
        case .shortcut: ShortcutPage(controller: controller)
        case .speech: SpeechPage(transcriber: controller.transcriber)
        case .writing: WritingPage()
        case .vocabulary: VocabularyPage()
        case .history: HistoryPage()
        case .privacy: PrivacyPage()
        }
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var router: SettingsRouter
    @ObservedObject var transcriber: Transcriber

    init(controller: DictationController, router: SettingsRouter) {
        self.controller = controller
        self.router = router
        self.transcriber = controller.transcriber
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                BoloMark(size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bolo").font(.system(size: 15, weight: .bold, design: .rounded))
                    HStack(spacing: 5) {
                        StatusDot(ok: isReady)
                        Text(statusText).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 38)
            .padding(.bottom, 18)

            VStack(spacing: 2) {
                ForEach(SettingsTab.allCases) { tab in
                    SidebarItem(tab: tab, selected: router.tab == tab) { router.tab = tab }
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            Text("Everything runs on this Mac")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(16)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(VisualEffect(material: .sidebar))
    }

    private var isReady: Bool { Permissions.allGranted && transcriber.isReady && controller.hotkeyActive }

    private var statusText: String {
        if !Permissions.allGranted || !controller.hotkeyActive { return "Needs setup" }
        if !transcriber.isReady { return transcriber.state.shortLabel }
        return "Ready"
    }
}

private struct SidebarItem: View {
    let tab: SettingsTab
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Color.white : Color.secondary)
                Text(tab.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.white : Color.primary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Brand.selection) : AnyShapeStyle(Color.primary.opacity(hovering ? 0.06 : 0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
    }
}

// MARK: - Home

private struct HomePage: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var transcriber: Transcriber
    @ObservedObject var settings = AppSettings.shared
    @State private var tick = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(controller: DictationController) {
        self.controller = controller
        self.transcriber = controller.transcriber
    }

    var body: some View {
        let _ = tick
        VStack(alignment: .leading, spacing: 18) {
            hero

            if !Permissions.allGranted || !controller.hotkeyActive {
                SetupCard(controller: controller, onChange: { tick += 1 })
            }

            if settings.hotkey == .fn {
                Card(title: "Stop fn from opening the emoji picker",
                     subtitle: "In Keyboard settings, set “Press 🌐 key to” to “Do Nothing”.") {
                    Button("Open Keyboard Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                    }
                }
            }

            Card(title: "Things to try") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    TryTile(say: "Let's meet Tuesday… no wait, Wednesday", get: "Let's meet Wednesday.")
                    TryTile(say: "First milk, second eggs, third bread", get: "1. Milk  2. Eggs  3. Bread")
                    TryTile(say: "Sounds good, see you there, press enter", get: "Types it and sends ⏎")
                    TryTile(say: "Hey team new line are we on question mark", get: "Hey team\nAre we on?")
                }
            }
        }
        .onReceive(timer) { _ in
            controller.refreshHotkey()
            tick += 1
        }
    }

    private var hero: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Brand.gradient)
            // A darker wash on the left keeps the white text readable on amber.
            LinearGradient(colors: [Color.black.opacity(0.22), .clear], startPoint: .leading, endPoint: .center)
            GlassDisc(diameter: 124, bars: [0.3, 0.55, 0.85, 1.0, 0.7, 0.45, 0.25], barWidth: 7)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 26)
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("Hold").font(.system(size: 26, weight: .bold, design: .rounded))
                    KeyCaps(hotkey: settings.hotkey, large: true)
                        .environment(\.colorScheme, .dark)
                    Text("and talk").font(.system(size: 26, weight: .bold, design: .rounded))
                }
                Text("Let go and your words appear wherever your cursor is.")
                    .font(.system(size: 13.5))
                    .opacity(0.85)
                modelStatus
            }
            .foregroundStyle(.white)
            .padding(24)
        }
        .frame(height: 168)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder private var modelStatus: some View {
        switch transcriber.state {
        case .downloading(let p):
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: p).tint(.white).frame(width: 260)
                Text("Downloading speech model… \(Int(p * 100))%").font(.system(size: 11.5)).opacity(0.85)
            }
        case .loading:
            Label("Loading speech model…", systemImage: "hourglass").font(.system(size: 12, weight: .medium)).opacity(0.9)
        case .ready:
            Label("Speech model ready", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .medium)).opacity(0.9)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12, weight: .medium)).lineLimit(1)
        case .idle:
            EmptyView()
        }
    }
}

private struct TryTile: View {
    let say: String
    let get: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("“\(say)”").font(.system(size: 12.5, weight: .medium))
            } icon: {
                Image(systemName: "mic.fill").foregroundStyle(Brand.accent)
            }
            Text(get)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.leading, 22)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
    }
}

private struct SetupCard: View {
    @ObservedObject var controller: DictationController
    let onChange: () -> Void

    var body: some View {
        Card(title: "Finish setting up", subtitle: "Bolo needs three permissions. Nothing leaves your Mac.") {
            VStack(spacing: 10) {
                PermissionRow(
                    symbol: "mic.fill", title: "Microphone", detail: "To hear you while you hold the key.",
                    granted: Permissions.microphone == .authorized
                ) {
                    if Permissions.microphone == .notDetermined {
                        Permissions.requestMicrophone { _ in onChange() }
                    } else {
                        Permissions.openSettings("Privacy_Microphone")
                    }
                }
                PermissionRow(
                    symbol: "keyboard", title: "Input Monitoring", detail: "To notice when you hold your talk key.",
                    granted: Permissions.inputMonitoring && controller.hotkeyActive
                ) {
                    // macOS only shows its own prompt once, so always take you to the right switch too.
                    Permissions.requestInputMonitoring()
                    controller.refreshHotkey()
                    Permissions.openSettings("Privacy_ListenEvent")
                }
                PermissionRow(
                    symbol: "accessibility", title: "Accessibility",
                    detail: "To type the text into your app. Newer macOS calls it “Device Control and Data Access”.",
                    granted: Permissions.accessibility
                ) {
                    Permissions.promptAccessibility()
                    Permissions.openSettings("Privacy_Accessibility")
                }
                Divider().padding(.vertical, 2)
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bolo is switched on in System Settings but still shows Allow?")
                            .font(.system(size: 12, weight: .medium))
                        Text("That switch is for your previous copy of Bolo. macOS treats each update as a new app. Reset, then switch Bolo on again when macOS asks.")
                            .font(.system(size: 11.5)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Reset and Ask Again") {
                        Permissions.resetStale()
                        if !Permissions.accessibility { Permissions.openSettings("Privacy_Accessibility") }
                        else if !Permissions.inputMonitoring { Permissions.openSettings("Privacy_ListenEvent") }
                        onChange()
                    }
                }
                HStack {
                    Text("Just switched something on? macOS sometimes needs Bolo to restart.")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Restart Bolo") { AppRelauncher.relaunch() }
                }
            }
        }
    }
}

private struct PermissionRow: View {
    let symbol: String
    let title: String
    let detail: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(granted ? Color.green : Brand.accent)
                .frame(width: 30, height: 30)
                .background(Circle().fill((granted ? Color.green : Brand.accent).opacity(0.13)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.green)
            } else {
                Button("Allow…", action: action).buttonStyle(.borderedProminent)
            }
        }
    }
}

enum AppRelauncher {
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-n", path]
        // Give this instance a moment to quit before the new one starts.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            try? task.run()
            NSApp.terminate(nil)
        }
    }
}

// MARK: - Talk key

private struct ShortcutPage: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings = AppSettings.shared
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Talk Key", subtitle: "Hold it to talk, let go to type. Any key or key combination works.")

            Card {
                HotkeyRecorder(controller: controller)
            }

            Card(title: "Quick picks") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 8)], spacing: 8) {
                    ForEach(Hotkey.presets, id: \.self) { key in
                        Button {
                            settings.hotkey = key
                        } label: {
                            Text(key.displayName)
                                .font(.system(size: 12, weight: settings.hotkey == key ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(settings.hotkey == key ? AnyShapeStyle(Brand.selection) : AnyShapeStyle(Color.primary.opacity(0.05)))
                                )
                                .foregroundStyle(settings.hotkey == key ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if controller.hotkeyNeedsAccessibility {
                Card(title: "One more permission for this key",
                     subtitle: "So \(settings.hotkey.displayName) doesn't also type into your app, Bolo needs Accessibility.") {
                    Button("Allow Accessibility…") {
                        Permissions.promptAccessibility()
                        Permissions.openSettings("Privacy_Accessibility")
                    }
                }
            }

            Card {
                SettingRow(title: "Play start and stop sounds") {
                    Toggle("", isOn: $settings.playSounds).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingRow(title: "Start Bolo automatically",
                           detail: "Bolo opens by itself in the menu bar when you turn on or log in to your Mac, so your talk key always works.") {
                    Toggle("", isOn: $launchAtLogin).labelsHidden().toggleStyle(.switch)
                        .onChange(of: launchAtLogin) { _, on in LaunchAtLogin.set(on) }
                }
            }
        }
    }
}

/// Click "Change", press the key or combination you want.
private struct HotkeyRecorder: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings = AppSettings.shared
    @State private var recording = false
    @State private var message: String?
    @State private var monitor: Any?
    @State private var pendingModifier: Int64?

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your talk key").font(.system(size: 12)).foregroundStyle(.secondary)
                if recording {
                    HStack(spacing: 8) {
                        RecordingDot()
                        Text("Press any key or combination…")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                    }
                    .frame(height: 32)
                } else {
                    KeyCaps(hotkey: settings.hotkey, large: true)
                }
                Text(message ?? (recording ? "Esc to cancel." : settings.hotkey.displayName))
                    .font(.system(size: 11.5))
                    .foregroundStyle(message == nil ? Color.secondary : Color.orange)
            }
            Spacer()
            if recording {
                Button("Cancel") { stop() }
            } else {
                Button("Change…") { start() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        message = nil
        pendingModifier = nil
        recording = true
        controller.pauseHotkey(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handle(event) ? nil : event
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        pendingModifier = nil
        controller.pauseHotkey(false)
    }

    /// Returns true when the event was used.
    private func handle(_ event: NSEvent) -> Bool {
        let code = Int64(event.keyCode)
        switch event.type {
        case .flagsChanged:
            guard let mod = KeyNames.modifierKeys[code] else { return true }
            let pressed = UInt64(event.modifierFlags.rawValue) & mod.mask != 0
            if pressed {
                pendingModifier = code
            } else if pendingModifier == code {
                // Pressed and released a modifier on its own: that's the key.
                save(Hotkey(keyCode: code))
            }
            return true
        case .keyDown:
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if code == 53, flags.isEmpty { stop(); return true }  // Esc
            let key = Hotkey(keyCode: code, modifiers: UInt64(flags.rawValue))
            if key.blocksTyping {
                message = "\(key.displayName) types text. Add a modifier like ⌃ or ⌥, or pick an F-key."
                pendingModifier = nil
                return true
            }
            save(key)
            return true
        default:
            return false
        }
    }

    private func save(_ key: Hotkey) {
        settings.hotkey = key
        message = nil
        stop()
    }
}

private struct RecordingDot: View {
    @State private var on = false
    var body: some View {
        Circle().fill(Color.red).frame(width: 9, height: 9)
            .opacity(on ? 1 : 0.3)
            .onAppear { withAnimation(.easeInOut(duration: 0.6).repeatForever()) { on = true } }
    }
}

// MARK: - Speech

private struct SpeechPage: View {
    @ObservedObject var transcriber: Transcriber
    @ObservedObject var settings = AppSettings.shared

    static let languages: [(String, String)] = [
        ("en+ur", "English + Roman Urdu"), ("en", "English only"), ("ur-roman", "Roman Urdu only"),
        ("auto", "Any language (original script)"), ("es", "Spanish"), ("fr", "French"), ("de", "German"),
        ("it", "Italian"), ("pt", "Portuguese"), ("nl", "Dutch"), ("hi", "Hindi"), ("ur", "Urdu"), ("ar", "Arabic"),
        ("zh", "Chinese"), ("ja", "Japanese"), ("ko", "Korean"), ("ru", "Russian"), ("tr", "Turkish"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Speech", subtitle: "Whisper runs on your Mac's Neural Engine. Pick speed or accuracy.")

            Card(title: "Model", subtitle: transcriber.state.label) {
                VStack(spacing: 8) {
                    ForEach(WhisperModelOption.all) { option in
                        ModelOptionRow(option: option, selected: settings.model == option.id) {
                            settings.model = option.id
                        }
                    }
                }
                if case .downloading(let p) = transcriber.state {
                    ProgressView(value: p)
                }
            }

            Card {
                SettingRow(title: "Language",
                           detail: settings.language == "en+ur"
                               ? "Speak English or Urdu; Bolo detects which, every time. Urdu is typed in Roman letters: “Ap kaise hain”."
                               : "English only is fastest. Other languages need the Best model.") {
                    Picker("", selection: $settings.language) {
                        ForEach(Self.languages, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                if settings.language != "en", settings.model.hasSuffix(".en") {
                    Label("English-only models can't do other languages. Pick Best above.", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5)).foregroundStyle(.orange)
                }
            }
        }
    }
}

private struct ModelOptionRow: View {
    let option: WhisperModelOption
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(selected ? Brand.accent : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.name).font(.system(size: 13, weight: .medium))
                    Text(option.detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Brand.accent.opacity(0.10) : Color.primary.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Brand.accent.opacity(0.5) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Writing

private struct WritingPage: View {
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Writing", subtitle: "How Bolo tidies what you say before typing it.")

            Card {
                SettingRow(title: "Make lists", detail: "“First…, second…, third…” becomes a numbered list.") {
                    Toggle("", isOn: $settings.formatLists).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingRow(title: "“Send it” presses Enter", detail: "“Press enter” at the end always does.") {
                    Toggle("", isOn: $settings.sendPhraseIsEnter).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingRow(title: "Learn names when I fix them", detail: "Fix a misspelled name right after Bolo types it, and it remembers.") {
                    Toggle("", isOn: $settings.learnFromEdits).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingRow(title: "Start chat messages lowercase", detail: "In Slack, Messages, WhatsApp and similar.") {
                    Toggle("", isOn: $settings.casualLowercase).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingRow(title: "Polish with Apple Intelligence",
                           detail: Polisher.isAvailable ? "An extra on-device pass for smoother grammar."
                               : Polisher.unavailableReason + " Bolo uses its built-in rules instead.") {
                    Toggle("", isOn: $settings.polishWithAppleIntelligence).labelsHidden().toggleStyle(.switch)
                }
            }

            StylesCard()
        }
    }
}

private struct StylesCard: View {
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        Card(title: "Style per app",
             subtitle: "Casual in chats, formal in email, plain in code editors. Browsers are matched by tab title. Override any app here.") {
            HStack(spacing: 8) {
                ForEach(WritingStyle.allCases) { style in
                    StyleBadge(style: style)
                }
            }
            if !settings.styleOverrides.isEmpty {
                VStack(spacing: 6) {
                    ForEach(settings.styleOverrides.keys.sorted(), id: \.self) { bundleID in
                        HStack {
                            AppIconView(bundleID: bundleID)
                            Text(appName(bundleID)).font(.system(size: 13))
                            Spacer()
                            Picker("", selection: Binding(
                                get: { settings.styleOverrides[bundleID] ?? .standard },
                                set: { settings.styleOverrides[bundleID] = $0 }
                            )) {
                                ForEach(WritingStyle.allCases) { Text($0.label).tag($0) }
                            }
                            .labelsHidden()
                            .frame(width: 130)
                            Button { settings.styleOverrides[bundleID] = nil } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Menu("Add an app…") {
                ForEach(runningApps(), id: \.0) { app in
                    Button(app.1) { settings.styleOverrides[app.0] = .standard }
                }
            }
            .fixedSize()
        }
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

private struct StyleBadge: View {
    let style: WritingStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(style.label).font(.system(size: 12, weight: .semibold))
            Text(example).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    private var example: String {
        switch style {
        case .casual: return "sounds good see you then"
        case .standard: return "Sounds good, see you then."
        case .formal: return "Hi Ena,\u{2028}…Best, Haider"
        case .code: return "rename fetchUsers"
        }
    }
}

private struct AppIconView: View {
    let bundleID: String
    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
        } else {
            Image(systemName: "app").frame(width: 20, height: 20)
        }
    }
}

// MARK: - Vocabulary

private struct VocabularyPage: View {
    @ObservedObject var store = VocabularyStore.shared
    @State private var newTerm = ""
    @State private var heard = ""
    @State private var written = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Vocabulary", subtitle: "Names and words Bolo should spell your way. They also help Whisper hear them right.")

            Card(title: "Your words") {
                HStack {
                    TextField("Add a name or term, e.g. Dayoung", text: $newTerm)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addTerm)
                    Button("Add", action: addTerm)
                        .buttonStyle(.borderedProminent)
                        .disabled(newTerm.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if store.vocabulary.terms.isEmpty {
                    Text("No words yet. Add the names you say most.").font(.system(size: 12)).foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(store.vocabulary.terms.reversed(), id: \.self) { term in
                            TermChip(term: term) { store.remove(term) }
                        }
                    }
                }
            }

            Card(title: "Fixes", subtitle: "When Bolo hears the left, it types the right. Learned automatically when you correct a name.") {
                ForEach(store.vocabulary.replacements.sorted(by: { $0.key < $1.key }), id: \.key) { pair in
                    HStack(spacing: 8) {
                        Text(pair.key).font(.system(size: 13)).foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").font(.system(size: 11)).foregroundStyle(.tertiary)
                        Text(pair.value).font(.system(size: 13, weight: .medium))
                        Spacer()
                        Button { store.removeReplacement(pair.key) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    TextField("Heard", text: $heard).textFieldStyle(.roundedBorder)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    TextField("Written", text: $written).textFieldStyle(.roundedBorder)
                    Button("Add") {
                        store.addReplacement(heard: heard, written: written)
                        heard = ""; written = ""
                    }
                    .disabled(heard.isEmpty || written.isEmpty)
                }
            }
        }
    }

    private func addTerm() {
        store.add(newTerm)
        newTerm = ""
    }
}

private struct TermChip: View {
    let term: String
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(term).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
            Spacer(minLength: 0)
            Button(action: onRemove) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0.4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Brand.accent.opacity(0.12)))
        .overlay(Capsule().strokeBorder(Brand.accent.opacity(0.3), lineWidth: 1))
        .onHover { hovering = $0 }
    }
}

// MARK: - History

private struct HistoryPage: View {
    @ObservedObject var history = History.shared
    @State private var search = ""
    @State private var confirmClear = false

    private var shown: [History.Entry] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return history.entries }
        return history.entries.filter { $0.text.localizedCaseInsensitiveContains(q) || ($0.app ?? "").localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom) {
                PageHeader(title: "History",
                           subtitle: "Everything you've dictated, saved on this Mac. It stays through quitting, updates and reinstalls.")
                Button("Clear All…") { confirmClear = true }.disabled(history.entries.isEmpty)
            }
            .confirmationDialog("Delete all \(history.entries.count) dictations?", isPresented: $confirmClear) {
                Button("Delete All", role: .destructive) { history.clear() }
            } message: {
                Text("This can't be undone.")
            }

            if history.entries.isEmpty {
                Card {
                    HStack(spacing: 10) {
                        Image(systemName: "waveform").foregroundStyle(Brand.accent)
                        Text("Nothing yet. Hold your talk key and say something.").foregroundStyle(.secondary)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search \(history.entries.count) dictations", text: $search).textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))

                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(shown) { entry in
                        HistoryRow(entry: entry) { history.delete(entry) }
                    }
                }
                if shown.isEmpty {
                    Text("No dictations match “\(search)”.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct HistoryRow: View {
    let entry: History.Entry
    let onDelete: () -> Void
    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                Text(entry.text).font(.system(size: 13)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 2) {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(entry.text, forType: .string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .frame(width: 26, height: 22)
                    }
                    .help("Copy")
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .foregroundStyle(hovering ? Color.red : Color.secondary)
                            .frame(width: 26, height: 22)
                    }
                    .help("Delete this dictation")
                    .onHover { hovering = $0 }
                }
                .buttonStyle(.borderless)
            }
            Text("\(entry.app ?? "Unknown app") · \(entry.style.label) · \(entry.date.formatted(date: .abbreviated, time: .shortened))")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .contextMenu {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.text, forType: .string)
            }
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}

// MARK: - Privacy

private struct PrivacyPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Privacy", subtitle: "Bolo is built to work entirely on your Mac.")

            Card {
                PrivacyPoint(symbol: "mic", title: "Audio stays here",
                             text: "Recorded only while you hold your talk key, transcribed on this Mac, then discarded. Never saved, never uploaded.")
                PrivacyPoint(symbol: "network.slash", title: "No servers, no account",
                             text: "Bolo has no analytics and nothing to log in to. Its only internet use is downloading the open-source speech model from huggingface.co, once. After that it works offline.")
                PrivacyPoint(symbol: "keyboard", title: "Keys are checked, not recorded",
                             text: "Bolo looks at each key press only to see if it's your talk key. It doesn't store or send what you type.")
                PrivacyPoint(symbol: "text.cursor", title: "Learning names",
                             text: "After typing, Bolo peeks at that same text box for up to 45 seconds to see if you fixed a name. Only the corrected word is kept. Turn this off in Writing.")
                PrivacyPoint(symbol: "clock.arrow.circlepath", title: "History stays on this Mac",
                             text: "The text of each dictation (never the audio) is saved in Application Support › Bolo › history.jsonl so it survives updates. Delete any entry, or all of them, in History.")
                PrivacyPoint(symbol: "doc.on.clipboard", title: "Clipboard",
                             text: "Bolo pastes through the clipboard and puts your previous clipboard back right after.")
            }

            Card(title: "Your data on disk") {
                HStack {
                    Text("Your history, vocabulary and the speech model are in Application Support › Bolo. Deleting the app leaves them; delete this folder to remove them.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.support]) }
                }
            }
        }
    }
}

private struct PrivacyPoint: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Brand.accent)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Brand.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
