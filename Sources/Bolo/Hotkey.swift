import AppKit
import Carbon.HIToolbox
import CoreGraphics

/// The key you hold to talk. Either a single modifier key on its own
/// (fn, Left Option, Right Command…) or any other key, optionally with
/// modifiers (F5, ⌃Space, ⌥`…).
struct Hotkey: Codable, Equatable, Hashable {
    /// Virtual key code (Carbon kVK_*).
    var keyCode: Int64
    /// Required modifiers for a normal key, as CGEventFlags raw bits
    /// (only ⌘ ⌃ ⌥ ⇧ count). Always 0 for a modifier-only hotkey.
    var modifiers: UInt64 = 0

    static let fn = Hotkey(keyCode: Int64(kVK_Function))

    static let presets: [Hotkey] = [
        .fn,
        Hotkey(keyCode: Int64(kVK_RightOption)),
        Hotkey(keyCode: Int64(kVK_Option)),
        Hotkey(keyCode: Int64(kVK_RightCommand)),
        Hotkey(keyCode: Int64(kVK_Command)),
        Hotkey(keyCode: Int64(kVK_RightControl)),
        Hotkey(keyCode: Int64(kVK_Control)),
        Hotkey(keyCode: Int64(kVK_RightShift)),
    ]

    var isModifierOnly: Bool { KeyNames.modifierKeys[keyCode] != nil }

    /// Device-specific flag bit that tells us whether this exact modifier (left vs right) is down.
    var modifierMask: UInt64? { KeyNames.modifierKeys[keyCode]?.mask }

    /// Is the key physically held right now? For catching a release that macOS didn't tell us about.
    var isPhysicallyDown: Bool {
        if CGEventSource.keyState(.hidSystemState, key: CGKeyCode(keyCode)) { return true }
        // keyState isn't dependable for modifiers, so also look at the modifier flags.
        let flags = CGEventSource.flagsState(.hidSystemState)
        switch Int(keyCode) {
        case kVK_Function: return flags.contains(.maskSecondaryFn)
        case kVK_Control, kVK_RightControl: return flags.contains(.maskControl)
        case kVK_Shift, kVK_RightShift: return flags.contains(.maskShift)
        case kVK_Command, kVK_RightCommand: return flags.contains(.maskCommand)
        case kVK_Option, kVK_RightOption: return flags.contains(.maskAlternate)
        default: return false
        }
    }

    static let relevantModifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    var requiredFlags: CGEventFlags { CGEventFlags(rawValue: modifiers).intersection(Hotkey.relevantModifiers) }

    /// Pieces to draw as keycaps: ["⌃", "Space"], ["Right ⌥"], ["fn"].
    var keycaps: [String] {
        if let mod = KeyNames.modifierKeys[keyCode] { return [mod.short] }
        var caps: [String] = []
        let f = requiredFlags
        if f.contains(.maskControl) { caps.append("⌃") }
        if f.contains(.maskAlternate) { caps.append("⌥") }
        if f.contains(.maskShift) { caps.append("⇧") }
        if f.contains(.maskCommand) { caps.append("⌘") }
        caps.append(KeyNames.name(for: keyCode))
        return caps
    }

    /// "Right Option", "Control + Space", "F5".
    var displayName: String {
        if let mod = KeyNames.modifierKeys[keyCode] { return mod.long }
        var parts: [String] = []
        let f = requiredFlags
        if f.contains(.maskControl) { parts.append("Control") }
        if f.contains(.maskAlternate) { parts.append("Option") }
        if f.contains(.maskShift) { parts.append("Shift") }
        if f.contains(.maskCommand) { parts.append("Command") }
        parts.append(KeyNames.name(for: keyCode))
        return parts.joined(separator: " + ")
    }

    /// A key that types a character with no modifier would stop you typing it.
    var blocksTyping: Bool {
        !isModifierOnly && requiredFlags.isEmpty && KeyNames.typingKeys.contains(keyCode)
    }

    /// Settings saved by older versions ("fn", "rightOption", ...).
    static func migrate(legacy: String) -> Hotkey? {
        switch legacy {
        case "fn": return .fn
        case "rightOption": return Hotkey(keyCode: Int64(kVK_RightOption))
        case "rightCommand": return Hotkey(keyCode: Int64(kVK_RightCommand))
        case "rightControl": return Hotkey(keyCode: Int64(kVK_RightControl))
        default: return nil
        }
    }
}

enum KeyNames {
    struct Modifier {
        let short: String
        let long: String
        let mask: UInt64
    }

    // Device-dependent bits from IOKit's NX_DEVICE*KEYMASK, so left and right are told apart.
    static let modifierKeys: [Int64: Modifier] = [
        Int64(kVK_Function): Modifier(short: "fn", long: "fn (Globe)", mask: CGEventFlags.maskSecondaryFn.rawValue),
        Int64(kVK_Control): Modifier(short: "Left ⌃", long: "Left Control", mask: 0x0000_0001),
        Int64(kVK_RightControl): Modifier(short: "Right ⌃", long: "Right Control", mask: 0x0000_2000),
        Int64(kVK_Shift): Modifier(short: "Left ⇧", long: "Left Shift", mask: 0x0000_0002),
        Int64(kVK_RightShift): Modifier(short: "Right ⇧", long: "Right Shift", mask: 0x0000_0004),
        Int64(kVK_Command): Modifier(short: "Left ⌘", long: "Left Command", mask: 0x0000_0008),
        Int64(kVK_RightCommand): Modifier(short: "Right ⌘", long: "Right Command", mask: 0x0000_0010),
        Int64(kVK_Option): Modifier(short: "Left ⌥", long: "Left Option", mask: 0x0000_0020),
        Int64(kVK_RightOption): Modifier(short: "Right ⌥", long: "Right Option", mask: 0x0000_0040),
    ]

    static let special: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Escape: "Esc", kVK_Delete: "Delete",
        kVK_ForwardDelete: "⌦", kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Help: "Help",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        kVK_F20: "F20", kVK_ANSI_KeypadEnter: "Enter", kVK_ANSI_KeypadClear: "Clear",
        kVK_ISO_Section: "§", kVK_JIS_Eisu: "英数", kVK_JIS_Kana: "かな",
    ]

    static let ansi: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F",
        kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R",
        kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z", kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Grave: "`", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
        kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
        kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/",
        kVK_ANSI_Keypad0: "Num 0", kVK_ANSI_Keypad1: "Num 1", kVK_ANSI_Keypad2: "Num 2", kVK_ANSI_Keypad3: "Num 3",
        kVK_ANSI_Keypad4: "Num 4", kVK_ANSI_Keypad5: "Num 5", kVK_ANSI_Keypad6: "Num 6", kVK_ANSI_Keypad7: "Num 7",
        kVK_ANSI_Keypad8: "Num 8", kVK_ANSI_Keypad9: "Num 9", kVK_ANSI_KeypadPlus: "Num +",
        kVK_ANSI_KeypadMinus: "Num -", kVK_ANSI_KeypadMultiply: "Num *", kVK_ANSI_KeypadDivide: "Num /",
        kVK_ANSI_KeypadDecimal: "Num .", kVK_ANSI_KeypadEquals: "Num =",
    ]

    /// Keys that type something when pressed alone.
    static let typingKeys: Set<Int64> = {
        var s = Set(ansi.keys.map(Int64.init))
        for k in [kVK_Space, kVK_Return, kVK_Tab, kVK_Delete, kVK_ForwardDelete, kVK_ISO_Section, kVK_ANSI_KeypadEnter] {
            s.insert(Int64(k))
        }
        return s
    }()

    static func name(for keyCode: Int64) -> String {
        let k = Int(keyCode)
        if let s = special[k] { return s }
        if let s = ansi[k] { return s }
        return "Key \(keyCode)"
    }
}
