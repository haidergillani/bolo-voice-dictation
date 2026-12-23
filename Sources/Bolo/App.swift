import AppKit
import Combine
import ServiceManagement
import SwiftUI
import BoloSpeech

@main
enum BoloMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // In the Dock if you want it there (Settings › Talk Key); always in the menu bar.
        app.setActivationPolicy(AppSettings.shared.showInDock ? .regular : .accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private let controller = DictationController()
    private var settingsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateIcon()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        NSApp.mainMenu = makeMainMenu()

        controller.onNeedsAttention = { [weak self] in self?.openSettings(tab: .home) }
        controller.start()
        // @Published fires before the value changes, so use the value it hands us.
        controller.$phase.sink { [weak self] phase in self?.updateIcon(phase) }.store(in: &cancellables)
        AppSettings.shared.$showInDock.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateActivationPolicy() }
        }.store(in: &cancellables)

        if !AppSettings.shared.hasCompletedOnboarding || !Permissions.allGranted {
            openSettings(tab: .home)
        }
    }

    /// Clicking Bolo in the Dock, Finder or Spotlight while it's running opens its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(tab: SettingsRouter.shared.tab)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { self.updateActivationPolicy() }
    }

    /// With "Show in Dock" off, Bolo still appears in the Dock and app switcher while its window is open.
    private func updateActivationPolicy() {
        let windowOpen = settingsWindow?.isVisible == true
        let policy: NSApplication.ActivationPolicy = AppSettings.shared.showInDock || windowOpen ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    private func updateIcon(_ phase: DictationController.Phase? = nil) {
        let name: String
        switch phase ?? controller.phase {
        case .idle, .processing: name = "waveform"
        case .recording: name = "waveform.circle.fill"
        }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Bolo")
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    // Rebuild the menu each time it opens so status lines are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let settings = AppSettings.shared

        let status: String
        if !controller.hotkeyActive {
            status = "⚠︎ Needs Accessibility permission"
        } else if controller.transcriber.isReady {
            status = "Hold \(settings.hotkey.displayName) and talk"
        } else {
            status = controller.transcriber.statusText
        }
        let statusItem = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)
        menu.addItem(.separator())

        let paste = NSMenuItem(title: "Paste Last Dictation", action: #selector(pasteLast), keyEquivalent: "")
        paste.target = self
        paste.isEnabled = !History.shared.entries.isEmpty
        menu.addItem(paste)

        if !History.shared.entries.isEmpty {
            let recent = NSMenuItem(title: "Recent", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for entry in History.shared.entries.prefix(10) {
                let title = entry.text.replacingOccurrences(of: "\n", with: " ")
                let item = NSMenuItem(title: String(title.prefix(60)) + (title.count > 60 ? "…" : ""),
                                      action: #selector(copyEntry(_:)), keyEquivalent: "")
                item.representedObject = entry.text
                item.target = self
                item.toolTip = "Copy to clipboard"
                sub.addItem(item)
            }
            recent.submenu = sub
            menu.addItem(recent)
        }
        menu.addItem(.separator())

        if !controller.hotkeyActive {
            let fix = NSMenuItem(title: "Set Up Permissions…", action: #selector(openSetup), keyEquivalent: "")
            fix.target = self
            menu.addItem(fix)
        }
        let open = NSMenuItem(title: "Settings…", action: #selector(openGeneral), keyEquivalent: ",")
        open.target = self
        menu.addItem(open)
        let vocab = NSMenuItem(title: "Vocabulary…", action: #selector(openVocabulary), keyEquivalent: "")
        vocab.target = self
        menu.addItem(vocab)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Bolo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func pasteLast() { controller.pasteLast() }

    @objc private func copyEntry(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func openGeneral() { openSettings(tab: .shortcut) }
    @objc private func openVocabulary() { openSettings(tab: .vocabulary) }
    @objc private func openSetup() { openSettings(tab: .home) }

    func openSettings(tab: SettingsTab) {
        SettingsRouter.shared.tab = tab
        if settingsWindow == nil {
            let view = SettingsView(controller: controller)
            let hosting = NSHostingController(rootView: view)
            // Let the window grow past the view's ideal size (resizing and full screen).
            hosting.sizingOptions = [.minSize]
            let window = NSWindow(contentViewController: hosting)
            window.title = "Bolo"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 880, height: 640))
            if !window.setFrameUsingName("BoloSettings") { window.center() }
            window.setFrameAutosaveName("BoloSettings")
            window.delegate = self
            settingsWindow = window
        }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// App, Edit and Window menus, so copy/paste, ⌘W, ⌘Q and full screen work in Bolo's window.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Bolo")
        appMenu.addItem(withTitle: "About Bolo", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openHome), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Bolo", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Bolo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let fullScreen = window.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        windowItem.submenu = window
        main.addItem(windowItem)
        NSApp.windowsMenu = window
        return main
    }

    @objc private func openHome() { openSettings(tab: SettingsRouter.shared.tab) }
}

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Bolo: launch at login change failed: \(error.localizedDescription)")
        }
    }
}
