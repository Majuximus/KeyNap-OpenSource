import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

struct MediaKeys: OptionSet, Sendable {
    let rawValue: Int
    static let volume = Self(rawValue: 1 << 0)
    static let brightness = Self(rawValue: 1 << 1)
    static let playback = Self(rawValue: 1 << 2)
    static let shortcuts = Self(rawValue: 1 << 3)
    static let all: Self = [.volume, .brightness, .playback, .shortcuts]

    var eventMask: CGEventMask {
        guard !isEmpty else { return 0 }
        var events: NSEvent.EventTypeMask = .systemDefined
        if contains(.shortcuts) { events.formUnion([.keyDown, .keyUp, .flagsChanged]) }
        return CGEventMask(events.rawValue)
    }

    func blocksControl(_ code: Int32) -> Bool {
        switch code {
        case NX_KEYTYPE_SOUND_UP, NX_KEYTYPE_SOUND_DOWN, NX_KEYTYPE_MUTE:
            contains(.volume)
        case NX_KEYTYPE_BRIGHTNESS_UP, NX_KEYTYPE_BRIGHTNESS_DOWN,
             NX_KEYTYPE_ILLUMINATION_UP, NX_KEYTYPE_ILLUMINATION_DOWN, NX_KEYTYPE_ILLUMINATION_TOGGLE:
            contains(.brightness)
        case NX_KEYTYPE_PLAY, NX_KEYTYPE_NEXT, NX_KEYTYPE_PREVIOUS, NX_KEYTYPE_FAST, NX_KEYTYPE_REWIND:
            contains(.playback)
        case NX_KEYTYPE_CAPS_LOCK, NX_KEYTYPE_HELP, NX_UP_ARROW_KEY, NX_DOWN_ARROW_KEY,
             NX_KEYTYPE_NUM_LOCK, NX_KEYTYPE_CONTRAST_UP, NX_KEYTYPE_CONTRAST_DOWN,
             NX_KEYTYPE_LAUNCH_PANEL, NX_KEYTYPE_EJECT, NX_KEYTYPE_VIDMIRROR, NX_KEYTYPE_MENU:
            contains(.shortcuts)
        default:
            false
        }
    }
}

/// One instance per lock. Track only currently held controls, so a press
/// that started before the lock can still release. Never read characters.
@MainActor
final class KeyGate {
    enum Decision { case pass, block, unlock }
    private let groups: MediaKeys
    private let shortcut: LocalShortcutPress
    private var heldControls: Set<Int32> = []
    private var heldKeys: Set<UInt16> = []

    init(groups: MediaKeys, shortcut: Shortcut) {
        self.groups = groups
        self.shortcut = LocalShortcutPress(shortcut)
    }

    func decide(_ event: NSEvent) -> Decision {
        switch event.type {
        case .systemDefined:
            let subtype = Int32(event.subtype.rawValue)
            if subtype == NX_SUBTYPE_EJECT_KEY || subtype == NX_SUBTYPE_MENU {
                return groups.contains(.shortcuts) ? .block : .pass
            }
            guard subtype == NX_SUBTYPE_AUX_CONTROL_BUTTONS else { return .pass }
            let code = Int32((event.data1 >> 16) & 0xffff)
            guard groups.blocksControl(code) else { return .pass }
            switch Int32((event.data1 >> 8) & 0xff) {
            case NX_KEYDOWN:
                if event.data1 & 1 == 0 { heldControls.insert(code) }
                return .block
            case NX_KEYUP: return heldControls.remove(code) != nil ? .block : .pass
            default: return .pass
            }
        case .keyDown, .keyUp:
            guard groups.contains(.shortcuts) else { return .pass }
            // Leave macOS Force Quit, Lock Screen and the physical power key alone.
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if event.keyCode == 0x7f ||
               (event.keyCode == kVK_Escape && flags.subtracting(.shift) == [.command, .option]) ||
               (event.keyCode == kVK_ANSI_Q && flags == [.control, .command]) { return .pass }
            if event.type == .keyDown {
                if !event.isARepeat { heldKeys.insert(event.keyCode) }
                _ = shortcut.released(by: event)
                return .block
            }
            guard heldKeys.remove(event.keyCode) != nil else { return .pass }
            return shortcut.released(by: event) ? .unlock : .block
        case .flagsChanged:
            // Let modifier releases through so a held modifier cannot stick.
            guard groups.contains(.shortcuts) else { return .pass }
            let modifier: NSEvent.ModifierFlags
            switch Int(event.keyCode) {
            case kVK_Function: modifier = .function
            case kVK_CapsLock: modifier = .capsLock
            case kVK_Command, kVK_RightCommand: modifier = .command
            case kVK_Option, kVK_RightOption: modifier = .option
            case kVK_Control, kVK_RightControl: modifier = .control
            case kVK_Shift, kVK_RightShift: modifier = .shift
            default: return .pass
            }
            return event.modifierFlags.contains(modifier) ? .block : .pass
        default:
            return .pass
        }
    }
}

@MainActor
protocol MediaFiltering: AnyObject {
    var isActive: Bool { get }
    func start(_ groups: MediaKeys, shortcut: Shortcut, unlock: @escaping @MainActor () -> Void) -> Bool
    func stop()
}

/// Installed only for a foreground session. Window-local input handling and
/// the registered Carbon shortcut continue to work independently.
@MainActor
final class MediaKeyTap: MediaFiltering {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var gate: KeyGate?
    private var unlock: (@MainActor () -> Void)?

    var isActive: Bool {
        guard let port, let source else { return false }
        return CFMachPortIsValid(port) && CFRunLoopSourceIsValid(source) && CGEvent.tapIsEnabled(tap: port)
    }

    func start(_ groups: MediaKeys, shortcut: Shortcut, unlock: @escaping @MainActor () -> Void) -> Bool {
        stop()
        guard !groups.isEmpty else { return false }
        // The source is scheduled only on the main run loop. It is removed
        // synchronously on that same thread before the owner can go away.
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: groups.eventMask, callback: { _, type, event, context in
                guard type != .tapDisabledByTimeout, type != .tapDisabledByUserInput,
                      let context, let key = NSEvent(cgEvent: event) else {
                    return Unmanaged.passUnretained(event)
                }
                let shouldBlock = MainActor.assumeIsolated {
                    let filter = Unmanaged<MediaKeyTap>.fromOpaque(context).takeUnretainedValue()
                    return filter.consume(key)
                }
                return shouldBlock ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        gate = KeyGate(groups: groups, shortcut: shortcut)
        self.unlock = unlock
        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        guard isActive else { stop(); return false }
        return true
    }

    private func consume(_ key: NSEvent) -> Bool {
        guard NSApp.isActive, let gate else { return false }
        switch gate.decide(key) {
        case .pass: return false
        case .block: return true
        case .unlock:
            // Let the callback return before invalidating its own run-loop source.
            if let unlock {
                self.unlock = nil
                Task { @MainActor in unlock() }
            }
            return true
        }
    }

    func stop() {
        gate = nil
        unlock = nil
        if let port { CGEvent.tapEnable(tap: port, enable: false) }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
        }
        if let port { CFMachPortInvalidate(port) }
        source = nil
        port = nil
    }

    isolated deinit { stop() }
}
