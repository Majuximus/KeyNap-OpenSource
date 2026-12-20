import AppKit
import Carbon.HIToolbox

struct Shortcut: Equatable, Codable {
    let code: UInt16
    let modifiers: UInt
    let key: String

    static let standard = Shortcut(code: UInt16(kVK_Escape),
                                   modifiers: NSEvent.ModifierFlags([.shift, .control]).rawValue,
                                   key: "Esc")

    private static let modifierKeys: [(NSEvent.ModifierFlags, Int, String, String)] = [
        (.control, controlKey, "⌃", "Control"),
        (.option, optionKey, "⌥", "Option"),
        (.shift, shiftKey, "⇧", "Shift"),
        (.command, cmdKey, "⌘", "Command")
    ]

    private static let modifierCodes: Set<Int> = [
        kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift, kVK_Option, kVK_RightOption,
        kVK_Control, kVK_RightControl, kVK_CapsLock, kVK_Function
    ]
    private static let functions = Dictionary(uniqueKeysWithValues: [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9,
        kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17,
        kVK_F18, kVK_F19, kVK_F20
    ].enumerated().map { ($0.element, "F\($0.offset + 1)") })
    private static let symbols = [
        kVK_Escape: "Esc", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Leertaste",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤"
    ]
    private static let keypad: Set<Int> = [
        kVK_ANSI_Keypad0, kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3,
        kVK_ANSI_Keypad4, kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7,
        kVK_ANSI_Keypad8, kVK_ANSI_Keypad9, kVK_ANSI_KeypadDecimal, kVK_ANSI_KeypadMultiply,
        kVK_ANSI_KeypadPlus, kVK_ANSI_KeypadDivide, kVK_ANSI_KeypadMinus, kVK_ANSI_KeypadEquals
    ]
    private static let supported: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    private var flags: NSEvent.ModifierFlags { .init(rawValue: modifiers) }
    var carbonFlags: UInt32 {
        Self.modifierKeys.reduce(0) { result, entry in
            flags.contains(entry.0) ? result | UInt32(entry.1) : result
        }
    }
    var identifier: UInt32 { (carbonFlags << 8) | UInt32(code) }
    // Keep saved key names stable across language switches, including Build 1 shortcuts.
    private func displayKey(in language: AppLanguage) -> String {
        Int(code) == kVK_Space ? language.text(.space) : key
    }

    func keycaps(in language: AppLanguage) -> [String] {
        Self.modifierKeys.filter { flags.contains($0.0) }.map { $0.2 } + [displayKey(in: language)]
    }

    func label(in language: AppLanguage) -> String { keycaps(in: language).joined() }

    func spoken(in language: AppLanguage) -> String {
        let modifiers = Self.modifierKeys.filter { flags.contains($0.0) }.map { $0.3 }
        return (modifiers + [displayKey(in: language)]).joined(separator: " + ")
    }

    var valid: Bool {
        let code = Int(self.code)
        guard code < 128, !Self.modifierCodes.contains(code),
              flags.isSubset(of: Self.supported) else { return false }
        if let function = Self.functions[code] { return key == function }
        // Never take over ordinary typing or Shift-based editing and navigation.
        guard !flags.isDisjoint(with: [.control, .option, .command]) else { return false }
        if code == kVK_Escape && flags.subtracting(.shift) == [.option, .command] { return false }
        if code == kVK_ANSI_Q && (flags == .command || flags == [.control, .command]) { return false }
        if code == kVK_Tab && flags.contains(.command) { return false }
        if let symbol = Self.symbols[code] { return key == symbol }
        // Printable labels depend on the layout used when the shortcut was chosen.
        guard key.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        if Self.keypad.contains(code) { return key.hasPrefix("Num ") && key.count == 5 }
        return key.count == 1
    }

    func matches(_ event: NSEvent) -> Bool {
        event.type == .keyDown && !event.isARepeat &&
            event.modifierFlags.intersection(Self.supported) == flags && event.keyCode == code
    }

    /// Called only in the open settings popover after clicking the shortcut.
    static func selected(by event: NSEvent) -> Shortcut? {
        guard event.type == .keyDown, !event.isARepeat else { return nil }
        let code = Int(event.keyCode)
        let flags = event.modifierFlags.intersection(supported)
        let key: String
        if let symbol = functions[code] ?? symbols[code] {
            key = symbol
        } else {
            guard !modifierCodes.contains(code), !flags.isDisjoint(with: [.control, .option, .command]),
                  let character = event.characters(byApplyingModifiers: []), character.count == 1,
                  character.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            let upper = character.uppercased()
            key = (keypad.contains(code) ? "Num " : "") + (upper.count == 1 ? upper : character)
        }
        let result = Shortcut(code: event.keyCode, modifiers: flags.rawValue, key: key)
        return result.valid ? result : nil
    }
}
