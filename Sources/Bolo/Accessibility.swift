import AppKit
import ApplicationServices
import AVFoundation
import BoloCore

/// Reads where you're typing (app, window title, text field) via the Accessibility API.
enum FocusReader {
    /// Another app that's busy can take seconds to answer. Don't let it hold Bolo up.
    static func limitWaiting() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
    }

    /// Asks the app for its window title, so call this away from the main thread.
    static func context(of app: NSRunningApplication) -> AppContext {
        var title: String? = nil
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        if let window: AXUIElement = attribute(axApp, kAXFocusedWindowAttribute) {
            title = attribute(window, kAXTitleAttribute)
        }
        return AppContext(bundleID: app.bundleIdentifier, appName: app.localizedName, windowTitle: title)
    }

    static func focusedElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        return attribute(system, kAXFocusedUIElementAttribute)
    }

    /// The text in a field, or nil for secure fields and apps that don't expose it.
    static func value(of element: AXUIElement) -> String? {
        if let subrole: String = attribute(element, kAXSubroleAttribute), subrole == (kAXSecureTextFieldSubrole as String) {
            return nil
        }
        return attribute(element, kAXValueAttribute)
    }

    /// The character just before the cursor, without reading the whole document.
    static func characterBeforeCursor() -> Character? {
        guard let element = focusedElement(),
              let selection: AXValue = attribute(element, kAXSelectedTextRangeAttribute) else { return nil }
        var range = CFRange()
        guard AXValueGetValue(selection, .cfRange, &range), range.location > 0 else { return nil }
        var before = CFRange(location: range.location - 1, length: 1)
        if let wanted = AXValueCreate(.cfRange, &before) {
            var out: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                element, kAXStringForRangeParameterizedAttribute as CFString, wanted, &out) == .success,
                let text = out as? String {
                return text.last
            }
        }
        // Some apps only offer the whole text.
        guard let text = value(of: element) as NSString?, range.location <= text.length else { return nil }
        return text.substring(with: NSRange(location: range.location - 1, length: 1)).last
    }

    static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success, let value else { return nil }
        if T.self == AXUIElement.self {
            guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! T)
        }
        if T.self == AXValue.self {
            guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
            return (value as! T)
        }
        return value as? T
    }
}

/// Microphone (to hear you) and Accessibility (to see your talk key and type the text).
/// With Accessibility on, Bolo doesn't need Input Monitoring: macOS lets a trusted app watch keys.
enum Permissions {
    static var microphone: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }

    static func requestMicrophone(_ done: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in DispatchQueue.main.async { done(granted) } }
    }

    static var accessibility: Bool { AXIsProcessTrusted() }

    static func promptAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static var inputMonitoring: Bool { CGPreflightListenEventAccess() }

    static func requestInputMonitoring() { _ = CGRequestListenEventAccess() }

    static var allGranted: Bool { microphone == .authorized && accessibility }

    /// macOS remembers permissions per build of an app that isn't signed by a registered developer.
    /// After updating Bolo, the switch in System Settings can show "on" for the old copy while the
    /// new one is still blocked. This forgets Bolo's old entries so macOS asks again for this copy.
    static func resetStale() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        var services: [String] = []
        if !accessibility { services.append("Accessibility") }
        for service in services {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            task.arguments = ["reset", service, bundleID]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try? task.run()
            task.waitUntilExit()
        }
        if services.contains("Accessibility") { promptAccessibility() }
    }

    static func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// After Bolo types something, peeks at the field a bit later. If you fixed a
/// name ("Ina" -> "Ena"), Bolo learns it so next time it's right.
@MainActor
final class CorrectionWatcher {
    private struct Pending {
        let element: AXUIElement
        var before: String
        var inserted: String
        let prefix: String
        let suffix: String
    }

    private var pending: Pending?
    private var tasks: [Task<Void, Never>] = []
    var onLearn: (([Correction]) -> Void)?

    /// Call right after pasting `inserted` into the focused field.
    func watch(inserted: String) {
        cancel()
        schedule(after: 0.4) { $0.snapshot(inserted: inserted) }
    }

    /// Call when you start a new dictation: compare now, then stop watching.
    func flush() {
        check()
        cancel()
    }

    func cancel() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        pending = nil
    }

    private func schedule(after seconds: Double, _ body: @escaping (CorrectionWatcher) -> Void) {
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            body(self)
        }
        tasks.append(task)
    }

    private func snapshot(inserted: String) {
        guard let element = FocusReader.focusedElement(), let value = FocusReader.value(of: element),
              value.count < 200_000, let range = value.range(of: inserted, options: .backwards) else { return }
        pending = Pending(element: element, before: value, inserted: inserted,
                          prefix: String(value[..<range.lowerBound]), suffix: String(value[range.upperBound...]))
        // Check a few times while you might be fixing things.
        for delay in [8.0, 20.0, 45.0] {
            schedule(after: delay) { $0.check() }
        }
    }

    private func check() {
        guard var p = pending, let now = FocusReader.value(of: p.element), now != p.before else { return }
        // Only trust edits inside what Bolo typed: the text around it must be unchanged.
        guard now.hasPrefix(p.prefix), now.hasSuffix(p.suffix),
              now.count >= p.prefix.count + p.suffix.count else { return }
        let start = now.index(now.startIndex, offsetBy: p.prefix.count)
        let end = now.index(now.endIndex, offsetBy: -p.suffix.count)
        guard start <= end else { return }
        let edited = String(now[start..<end])
        let corrections = CorrectionLearner.learn(inserted: p.inserted, edited: edited)
        if !corrections.isEmpty {
            onLearn?(corrections)
            // Don't learn the same fix twice.
            p.before = now
            p.inserted = edited
            pending = p
        }
    }
}
