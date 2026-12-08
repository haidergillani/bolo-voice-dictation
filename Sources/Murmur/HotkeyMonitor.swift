import AppKit
import CoreGraphics

/// Watches one modifier key system-wide: press to start, release to stop.
///
/// Uses a listen-only CGEvent tap, which needs Input Monitoring (or Accessibility)
/// permission. Pressing any other key while holding it cancels, so shortcuts like
/// fn+F or ⌘→ still work normally.
final class HotkeyMonitor {
    var onPress: (@MainActor () -> Void)?
    var onRelease: (@MainActor () -> Void)?
    var onCancel: (@MainActor () -> Void)?

    var choice: HotkeyChoice = .fn {
        didSet { isDown = false }
    }

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private(set) var isDown = false

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
            | (CGEventMask(1) << CGEventType.keyDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: hotkeyTapCallback,
            userInfo: refcon
        ) else {
            return false
        }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
        isDown = false
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .flagsChanged:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            guard code == choice.keyCode else {
                // Another modifier joined in (e.g. fn+⌃ shortcuts): not a dictation.
                if isDown, otherModifierPressed(event.flags) { cancel() }
                return
            }
            let pressed = isPressed(event.flags)
            if pressed && !isDown {
                isDown = true
                DispatchQueue.main.async { MainActor.assumeIsolated { self.onPress?() } }
            } else if !pressed && isDown {
                isDown = false
                DispatchQueue.main.async { MainActor.assumeIsolated { self.onRelease?() } }
            }
        case .keyDown:
            if isDown { cancel() }
        default:
            break
        }
    }

    private func cancel() {
        isDown = false
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onCancel?() } }
    }

    private func isPressed(_ flags: CGEventFlags) -> Bool {
        switch choice {
        case .fn: return flags.contains(.maskSecondaryFn)
        case .rightOption: return flags.contains(.maskAlternate)
        case .rightCommand: return flags.contains(.maskCommand)
        case .rightControl: return flags.contains(.maskControl)
        }
    }

    private func otherModifierPressed(_ flags: CGEventFlags) -> Bool {
        var others: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
        switch choice {
        case .fn: break
        case .rightOption: others.remove(.maskAlternate)
        case .rightCommand: others.remove(.maskCommand)
        case .rightControl: others.remove(.maskControl)
        }
        return !flags.intersection(others).isEmpty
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
    } else {
        monitor.handle(type: type, event: event)
    }
    return Unmanaged.passUnretained(event)
}
