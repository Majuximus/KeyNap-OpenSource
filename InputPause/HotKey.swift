import Carbon.HIToolbox

/// macOS only delivers the registered combination. No global keyboard monitor.
@MainActor
final class HotKey {
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private var registered: Shortcut?
    private var pressed = false
    private let signature: OSType = 0x49504155 // IPAU
    var onRelease: (() -> Void)?

    private func installHandler() -> Bool {
        var specs = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id
            )
            guard result == noErr else { return result }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            let down = GetEventKind(event) == kEventHotKeyPressed
            return MainActor.assumeIsolated {
                guard id.signature == hotKey.signature, id.id == hotKey.registered?.identifier
                else { return OSStatus(eventNotHandledErr) }
                let shouldToggle = hotKey.pressed && !down
                hotKey.pressed = down
                if shouldToggle { hotKey.onRelease?() }
                return noErr
            }
        }, specs.count, &specs, Unmanaged.passUnretained(self).toOpaque(), &handler)
        return result == noErr
    }

    func register(_ shortcut: Shortcut) -> Bool {
        if registered?.identifier == shortcut.identifier { return true }
        guard shortcut.valid, handler != nil || installHandler() else { return false }
        // Keep the working shortcut if another application already uses the new one.
        var next: EventHotKeyRef?
        let id = EventHotKeyID(signature: signature, id: shortcut.identifier)
        let result = RegisterEventHotKey(
            UInt32(shortcut.code), shortcut.carbonFlags, id,
            GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &next
        )
        guard result == noErr, let next else { return false }
        if let registration { UnregisterEventHotKey(registration) }
        registration = next
        registered = shortcut
        pressed = false
        return true
    }

    // A timer or a focus change may end the session with the key still down.
    func cancelPress() { pressed = false }

    func invalidate() {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
        registration = nil
        registered = nil
        handler = nil
        pressed = false
    }
}
