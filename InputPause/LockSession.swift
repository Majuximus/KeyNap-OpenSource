import AppKit

struct LockSession {
    private let expires: ContinuousClock.Instant?

    init(limit: TimeLimit, now: ContinuousClock.Instant) {
        expires = limit == .manual ? nil : now + .seconds(limit.rawValue * 60)
    }

    func remaining(at now: ContinuousClock.Instant) -> Int? {
        guard let expires else { return nil }
        let time = now.duration(to: expires).components
        return max(0, Int(time.seconds) + (time.attoseconds > 0 ? 1 : 0))
    }

    // Only events delivered to our own application. AppKit, system and Carbon
    // hot-key messages continue to reach their normal destinations.
    static let blocked: NSEvent.EventTypeMask = [
        .keyDown, .keyUp, .flagsChanged, .mouseMoved, .mouseEntered, .mouseExited,
        .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp,
        .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel,
        .tabletPoint, .tabletProximity, .gesture, .magnify, .smartMagnify, .swipe,
        .rotate, .pressure, .directTouch, .changeMode, .cursorUpdate
    ]
}
