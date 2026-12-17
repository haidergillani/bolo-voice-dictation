import AppKit
import CoreGraphics

/// Watches your talk key system-wide: press to start, release to stop.
///
/// It only compares each key event's key code against your chosen key. It never
/// records, stores or sends what you type.
///
/// - A modifier key on its own (fn, Left Option…) is watched and never blocked, so
///   it keeps working normally. Pressing another key while holding it cancels the
///   dictation, so shortcuts like ⌥← still work.
/// - A normal key (F5, ⌃Space…) is swallowed while it's your talk key, so it doesn't
///   also type into the app. That needs Accessibility permission.
final class HotkeyMonitor {
    var onPress: (@MainActor () -> Void)?
    var onRelease: (@MainActor () -> Void)?
    var onCancel: (@MainActor () -> Void)?

    var hotkey: Hotkey = .fn {
        didSet { isDown = false }
    }
    /// While you're recording a new key in Settings.
    var isPaused = false {
        didSet { if isPaused { isDown = false } }
    }

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private(set) var isDown = false
    /// Whether the tap can swallow keys (needs Accessibility) or only listen.
    private(set) var canBlock = false
    private let ownPID = Int64(getpid())

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
            | (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        // Prefer a tap that can swallow the key; fall back to listen-only.
        for option in [CGEventTapOptions.defaultTap, .listenOnly] {
            if let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: option,
                eventsOfInterest: mask,
                callback: hotkeyTapCallback,
                userInfo: refcon
            ) {
                self.tap = tap
                canBlock = option == .defaultTap
                let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
                runLoopSource = source
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
                CGEvent.tapEnable(tap: tap, enable: true)
                return true
            }
        }
        return false
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
        isDown = false
        canBlock = false
    }

    /// Restart, e.g. after Accessibility was granted so normal keys can be swallowed.
    func restart() {
        stop()
        start()
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Returns true to swallow the event.
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Bool {
        guard !isPaused else { return false }
        // Ignore keys Bolo itself sends (the ⌘V paste and Return).
        if event.getIntegerValueField(.eventSourceUnixProcessID) == ownPID { return false }
        let code = event.getIntegerValueField(.keyboardEventKeycode)

        if hotkey.isModifierOnly {
            switch type {
            case .flagsChanged:
                if code == hotkey.keyCode, let mask = hotkey.modifierMask {
                    let pressed = event.flags.rawValue & mask != 0
                    if pressed && !isDown { press() } else if !pressed && isDown { release() }
                } else if isDown, KeyNames.modifierKeys[code] != nil, code != Int64(57) {
                    // Another modifier joined in: it's a shortcut, not dictation.
                    if event.flags.rawValue & (KeyNames.modifierKeys[code]?.mask ?? 0) != 0 { cancel() }
                }
            case .keyDown:
                if isDown { cancel() }
            default:
                break
            }
            return false
        }

        // A normal key, maybe with modifiers.
        guard code == hotkey.keyCode else { return false }
        switch type {
        case .keyDown:
            let mods = event.flags.intersection(Hotkey.relevantModifiers)
            guard mods == hotkey.requiredFlags || isDown else { return false }
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return canBlock }
            if !isDown { press() }
            return canBlock
        case .keyUp:
            guard isDown else { return false }
            release()
            return canBlock
        default:
            return false
        }
    }

    private func press() {
        isDown = true
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onPress?() } }
    }

    private func release() {
        isDown = false
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onRelease?() } }
    }

    private func cancel() {
        isDown = false
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onCancel?() } }
    }
}

private func hotkeyTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        monitor.reenable()
        return Unmanaged.passUnretained(event)
    }
    return monitor.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
}
