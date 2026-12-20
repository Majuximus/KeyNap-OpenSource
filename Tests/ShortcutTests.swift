import AppKit
import Carbon.HIToolbox
import XCTest
@testable import InputPause

final class ShortcutTests: XCTestCase {
    private func shortcut(_ code: Int, _ flags: NSEvent.ModifierFlags, _ key: String) -> Shortcut {
        Shortcut(code: UInt16(code), modifiers: flags.rawValue, key: key)
    }

    func testShiftEditingAndForceQuitAreUnavailableToRecorder() throws {
        let shift = NSEvent.ModifierFlags.shift
        for (code, flags) in [
            (kVK_Tab, shift), (kVK_Space, shift), (kVK_Return, shift),
            (kVK_LeftArrow, shift), (kVK_Delete, shift),
            (kVK_Escape, NSEvent.ModifierFlags([.shift, .option, .command]))
        ] {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
                    modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                    characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                    keyCode: UInt16(code)))
            XCTAssertNil(Shortcut.selected(by: event), "Key code \(code)")
        }
    }

    func testSupportedShortcutsRemainValid() {
        XCTAssertTrue(Shortcut.standard.valid)
        XCTAssertTrue(shortcut(kVK_F1, [], "F1").valid)
        XCTAssertTrue(shortcut(kVK_F20, .shift, "F20").valid)
        XCTAssertTrue(shortcut(kVK_Space, [.control, .shift], "Leertaste").valid)
        XCTAssertTrue(shortcut(kVK_ANSI_Keypad3, .option, "Num 3").valid)
        XCTAssertTrue(shortcut(kVK_ANSI_Y, [.option, .command], "Z").valid)
    }

    @MainActor func testInvalidStoredShortcutsFallBackToStandard() async throws {
        let suite = "InputPauseTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let modifierCodes = [kVK_Command, kVK_RightCommand, kVK_Control, kVK_RightControl,
                             kVK_Option, kVK_RightOption, kVK_Shift, kVK_RightShift, kVK_CapsLock, kVK_Function]
        let invalid = modifierCodes.map { shortcut($0, .control, "K") } + [
            shortcut(kVK_Tab, .shift, "⇥"), shortcut(kVK_Space, .shift, "Leertaste"),
            shortcut(kVK_Escape, [.shift, .option, .command], "Esc"),
            shortcut(kVK_F9, [], "F10"), shortcut(kVK_Escape, .control, "F9"),
            shortcut(kVK_UpArrow, .option, "↓"), shortcut(kVK_ANSI_K, .control, "F1")
        ]
        for candidate in invalid {
            defaults.set(try JSONEncoder().encode(candidate), forKey: "shortcut")
            XCTAssertEqual(Preferences(defaults: defaults).shortcut, .standard, "\(candidate)")
        }
    }

    @MainActor func testCancelSelectionRestoresRegistrationWarning() async throws {
        let suite = "InputPauseTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        preferences.choose(.standard) { _ in false }
        let conflict = try XCTUnwrap(preferences.warning)
        preferences.beginSelection { _ in XCTFail("No input expected") }
        XCTAssertTrue(preferences.choosing)
        XCTAssertNil(preferences.warning)
        preferences.warning = .invalid
        preferences.cancelSelection()
        XCTAssertEqual(preferences.warning, conflict)
        XCTAssertFalse(preferences.ready)
        preferences.choose(.standard) { _ in true }
        XCTAssertNil(preferences.warning)
        XCTAssertTrue(preferences.ready)
    }

    func testLocalFallbackMatchesOnlyConfiguredShortcut() throws {
        for (flags, code, matches) in [
            (NSEvent.ModifierFlags([.shift, .control]), kVK_Escape, true),
            ([.shift, .control, .capsLock], kVK_Escape, true),
            ([.control], kVK_Escape, false),
            ([.shift, .command], kVK_Escape, false),
            ([.shift, .control, .option], kVK_Escape, false),
            ([.shift, .control], kVK_ANSI_X, false)
        ] {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
                    modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                    characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                    keyCode: UInt16(code)))
            XCTAssertEqual(Shortcut.standard.matches(event), matches)
        }
    }

    func testCustomLetterShortcutFromLocalKeyEvent() throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
                    modifierFlags: [.option, .command], timestamp: 0, windowNumber: 0, context: nil,
                    characters: "k", charactersIgnoringModifiers: "k", isARepeat: false,
                    keyCode: UInt16(kVK_ANSI_K)))
        let key = try XCTUnwrap(Shortcut.selected(by: event))
        XCTAssertEqual(key.label(in: .english), "⌥⌘K")
        XCTAssertTrue(key.matches(event))
    }

    // Send synthetic hot-key notifications to this test process only. No global
    // events are generated and the handler is never connected to the real shield.
    @MainActor func testSystemShortcutRegistrationAndRelease() async throws {
        let hotKey = HotKey()
        defer { hotKey.invalidate() }
        var count = 0
        hotKey.onRelease = { count += 1 }
        // A running copy of the app can already own the default shortcut.
        let candidate = hotKey.register(.standard) ? Shortcut.standard
            : shortcut(kVK_F19, [.control, .option, .shift, .command], "F19")
        try XCTSkipUnless(hotKey.register(candidate), "Beide Testkürzel sind auf diesem Mac bereits belegt.")
        func send(_ kind: Int) throws {
            var event: EventRef?
            let result = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), 0, 0, &event)
            XCTAssertEqual(result, noErr)
            let message = try XCTUnwrap(event)
            var key = EventHotKeyID(signature: 0x49504155, id: candidate.identifier)
            XCTAssertEqual(SetEventParameter(message, EventParamName(kEventParamDirectObject),
                                             EventParamType(typeEventHotKeyID),
                                             MemoryLayout<EventHotKeyID>.size, &key), noErr)
            XCTAssertEqual(SendEventToEventTarget(message, GetApplicationEventTarget()), noErr)
        }
        try send(kEventHotKeyReleased)
        XCTAssertEqual(count, 0)
        try send(kEventHotKeyPressed)
        try send(kEventHotKeyPressed)
        XCTAssertEqual(count, 0)
        try send(kEventHotKeyReleased)
        XCTAssertEqual(count, 1)
        try send(kEventHotKeyPressed)
        hotKey.cancelPress()
        try send(kEventHotKeyReleased)
        XCTAssertEqual(count, 1)
        try send(kEventHotKeyPressed)
        try send(kEventHotKeyReleased)
        XCTAssertEqual(count, 2)
    }
}
