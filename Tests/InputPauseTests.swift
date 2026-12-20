import Carbon.HIToolbox
import SwiftUI
import XCTest
@testable import InputPause

@MainActor
final class FakeSurface: LockSurface {
    var hasFocus = true
    var screensMatch = true
    var canEngage = true
    var shown: ShieldStatus?
    var dismissals = 0
    var onShow: (() -> Void)?
    var onEngage: (() -> Void)?
    var onDismiss: (() -> Void)?

    func show(_ status: ShieldStatus) {
        shown = status
        onShow?()
    }
    var unlock: (() -> Void)?
    func engage(unlock: @escaping @MainActor () -> Void) -> Bool {
        self.unlock = unlock
        onEngage?()
        return canEngage && hasFocus
    }
    func dismiss() {
        dismissals += 1
        onDismiss?()
        shown = nil
    }
}

final class InputPauseTests: XCTestCase {
    @MainActor private func temporaryDefaults() throws -> UserDefaults {
        let suite = "InputPauseTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        // Shared lifecycle tests use standard mode and never install a tap.
        defaults.set(0, forKey: "mediaKeys")
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    @MainActor private func waitFor(_ predicate: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !predicate() && .now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(predicate())
    }

    private func key(_ code: Int, _ flags: NSEvent.ModifierFlags,
                     repeatKey: Bool = false, type: NSEvent.EventType = .keyDown) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                     timestamp: 0, windowNumber: 0, context: nil,
                                     characters: "", charactersIgnoringModifiers: "",
                                     isARepeat: repeatKey, keyCode: UInt16(code)))
    }

    @MainActor func testDefaultsAndPersistence() async throws {
        let defaults = try temporaryDefaults()
        let settings = Preferences(defaults: defaults)
        XCTAssertEqual(settings.shortcut.label(in: .english), "⌃⇧Esc")
        XCTAssertEqual(settings.shortcut.carbonFlags, UInt32(controlKey | shiftKey))
        XCTAssertEqual(settings.limit, .manual)
        XCTAssertTrue(settings.sound)
        XCTAssertFalse(settings.ready)
        let custom = try XCTUnwrap(Shortcut.selected(by: key(kVK_DownArrow, [.option, .command, .capsLock])))
        XCTAssertEqual(custom.label(in: .english), "⌥⌘↓")
        settings.choose(custom) { _ in true }
        settings.sound = false
        settings.limit = .five
        let restored = Preferences(defaults: defaults)
        XCTAssertEqual(restored.shortcut, custom)
        XCTAssertEqual(restored.limit, .five)
        XCTAssertFalse(restored.sound)
        XCTAssertFalse(restored.ready)
        XCTAssertFalse(restored.choosing)
    }

    @MainActor func testShortcutFailurePreservesWorkingSelection() async throws {
        let defaults = try temporaryDefaults()
        let settings = Preferences(defaults: defaults)
        settings.choose(.standard) { _ in false }
        XCTAssertFalse(settings.ready)
        XCTAssertNotNil(settings.warning)
        settings.choose(.standard) { _ in true }
        let custom = try XCTUnwrap(Shortcut.selected(by: key(kVK_F9, [])))
        XCTAssertEqual(custom.label(in: .english), "F9")
        settings.choose(custom) { _ in false }
        XCTAssertTrue(settings.ready)
        XCTAssertEqual(settings.shortcut, .standard)
        XCTAssertNil(defaults.data(forKey: "shortcut"))
        XCTAssertNotNil(settings.warning)
    }

    @MainActor func testInvalidStoredValuesFallBack() async throws {
        let defaults = try temporaryDefaults()
        defaults.set(-1, forKey: "lockMinutes")
        defaults.set(Data([0]), forKey: "shortcut")
        let settings = Preferences(defaults: defaults)
        XCTAssertEqual(settings.shortcut, .standard)
        XCTAssertEqual(settings.limit, .manual)
    }

    func testReservedCombinationsAndNormalTypingAreRejected() throws {
        XCTAssertNil(try Shortcut.selected(by: key(kVK_Escape, [.command, .option])))
        XCTAssertNil(try Shortcut.selected(by: key(kVK_Tab, [.command])))
        XCTAssertNil(try Shortcut.selected(by: key(kVK_ANSI_Q, [.control, .command])))
        XCTAssertNil(try Shortcut.selected(by: key(kVK_ANSI_A, [])))
        XCTAssertNil(try Shortcut.selected(by: key(kVK_ANSI_A, [.shift])))
        XCTAssertNil(try Shortcut.selected(by: key(kVK_Escape, [])))
        XCTAssertNil(try Shortcut.selected(by: key(kVK_F10, [], repeatKey: true)))
        XCTAssertEqual(try Shortcut.selected(by: key(kVK_Escape, [.shift, .control])), .standard)
        let alternate = try XCTUnwrap(Shortcut.selected(by: key(kVK_Escape, [.control])))
        XCTAssertNotEqual(alternate.identifier, Shortcut.standard.identifier)
    }

    func testManualSessionHasNoHiddenTimeout() {
        let start = ContinuousClock.now
        let lock = LockSession(limit: .manual, now: start)
        XCTAssertNil(lock.remaining(at: start + .seconds(86_400)))
    }

    func testAllTimersRoundUpAndExpire() {
        let start = ContinuousClock.now
        for time in TimeLimit.allCases where time != .manual {
            let lock = LockSession(limit: time, now: start)
            let end = start + .seconds(time.rawValue * 60)
            XCTAssertEqual(lock.remaining(at: start), time.rawValue * 60)
            XCTAssertEqual(lock.remaining(at: end - .milliseconds(10)), 1)
            XCTAssertEqual(lock.remaining(at: end), 0)
            XCTAssertEqual(lock.remaining(at: end + .seconds(60)), 0)
        }
    }

    func testLocalFilterProtectsAppInputAndPreservesSystemEvents() {
        let expected: NSEvent.EventTypeMask = [
            .keyUp, .keyDown, .flagsChanged, .mouseMoved, .leftMouseDown, .leftMouseUp,
            .rightMouseDown, .otherMouseDown, .leftMouseDragged, .scrollWheel,
            .swipe, .rotate, .pressure, .magnify, .smartMagnify, .gesture
        ]
        XCTAssertTrue(expected.isSubset(of: LockSession.blocked))
        XCTAssertTrue(LockSession.blocked.isDisjoint(with: [.systemDefined, .applicationDefined, .appKitDefined]))
    }

    @MainActor func testLocalPressDoesNotReuseLostRelease() async throws {
        let press = LocalShortcutPress(.standard)
        let chord = try key(kVK_Escape, [.control, .shift])
        let release = try key(kVK_Escape, [], type: .keyUp)
        XCTAssertFalse(press.released(by: chord))
        // The key-up was lost. An ordinary Esc must not complete the old chord.
        XCTAssertFalse(press.released(by: try key(kVK_Escape, [])))
        XCTAssertFalse(press.released(by: release))
        XCTAssertFalse(press.released(by: try key(kVK_Escape, [.control, .shift], repeatKey: true)))
        XCTAssertFalse(press.released(by: release))
    }

    @MainActor func testLocalPressIgnoresRepeatAndUnlocksOnlyOnce() async throws {
        let press = LocalShortcutPress(.standard)
        let release = try key(kVK_Escape, [], type: .keyUp)
        XCTAssertFalse(press.released(by: release))
        XCTAssertFalse(press.released(by: try key(kVK_Escape, [.control, .shift])))
        XCTAssertFalse(press.released(by: try key(kVK_Escape, [], repeatKey: true)))
        XCTAssertFalse(press.released(by: try key(kVK_ANSI_X, [], type: .keyUp)))
        XCTAssertTrue(press.released(by: release))
        XCTAssertFalse(press.released(by: release))
    }

    @MainActor func testNoLockWithoutRegisteredShortcut() async throws {
        let surface = FakeSurface()
        let settings = Preferences(defaults: try temporaryDefaults())
        let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()), shield: surface, play: { _ in XCTFail() })
        lock.start()
        XCTAssertFalse(lock.isPresenting)
        XCTAssertNil(surface.shown)
    }

    @MainActor func testLockAndUnlockAreIdempotentAndPlayDistinctCues() async throws {
        let surface = FakeSurface()
        let settings = Preferences(defaults: try temporaryDefaults())
        settings.choose(.standard) { _ in true }
        var played: [Chimes.Cue] = []
        let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()), shield: surface) { played.append($0) }
        lock.start()
        lock.start()
        try await waitFor { surface.shown?.active == true }
        XCTAssertNil(surface.shown?.seconds)
        surface.unlock?()
        lock.stop()
        XCTAssertEqual(surface.dismissals, 1)
        XCTAssertFalse(lock.isPresenting)
        XCTAssertEqual(played, [.lock, .unlock])
    }

    @MainActor func testAnimationOnlyAfterEngagementAndNormalReleaseEvenWhenMuted() async throws {
        let surface = FakeSurface()
        let settings = Preferences(defaults: try temporaryDefaults())
        settings.sound = false
        settings.choose(.standard) { _ in true }
        let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()),
                                  shield: surface, play: { _ in XCTFail("Sounds disabled") })
        var transitions: [LockController.Transition] = []
        lock.onTransition = { transition in
            XCTAssertEqual(surface.shown?.active == true, transition == .engaged)
            transitions.append(transition)
        }
        lock.start()
        lock.stop()
        XCTAssertTrue(transitions.isEmpty)
        lock.start()
        try await waitFor { surface.shown?.active == true }
        surface.unlock?()
        lock.stop()
        XCTAssertEqual(transitions, [.engaged, .released])
        lock.start()
        try await waitFor { surface.shown?.active == true }
        lock.stop(.interrupted)
        XCTAssertEqual(transitions, [.engaged, .released, .engaged])
        surface.canEngage = false
        lock.start()
        try await waitFor { !lock.isPresenting }
        XCTAssertEqual(transitions, [.engaged, .released, .engaged])
    }

    @MainActor func testWakeStartsAfterInputReleaseAndBeforeFocusReturns() async throws {
        let surface = FakeSurface()
        let settings = Preferences(defaults: try temporaryDefaults())
        settings.choose(.standard) { _ in true }
        let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()),
                                  shield: surface, play: { _ in })
        var wakeStarted = false
        var finished = false
        lock.onTransition = { transition in
            guard transition == .released else { return }
            XCTAssertNil(surface.shown)
            XCTAssertFalse(finished)
            wakeStarted = true
        }
        lock.onFinish = { reason in
            XCTAssertEqual(reason, .unlocked)
            XCTAssertTrue(wakeStarted)
            finished = true
        }
        lock.start()
        try await waitFor { surface.shown?.active == true }
        surface.unlock?()
        XCTAssertTrue(finished)
    }

    @MainActor func testPreviousUnlockCannotEndNewSession() async throws {
        let surface = FakeSurface()
        let settings = Preferences(defaults: try temporaryDefaults())
        settings.choose(.standard) { _ in true }
        let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()), shield: surface, play: { _ in })
        lock.start()
        try await waitFor { surface.shown?.active == true }
        let first = try XCTUnwrap(surface.shown)
        let staleUnlock = try XCTUnwrap(surface.unlock)
        lock.stop()
        lock.start()
        try await waitFor { surface.shown?.active == true }
        XCTAssertFalse(surface.shown === first)
        withExtendedLifetime(first) { staleUnlock() }
        XCTAssertTrue(lock.isPresenting)
        XCTAssertEqual(surface.dismissals, 1)
        surface.unlock?()
        XCTAssertFalse(lock.isPresenting)
        XCTAssertEqual(surface.dismissals, 2)
    }

    @MainActor func testInterruptionDuringShowOrEngageFinishesCleanupBeforeRestart() async throws {
        let settings = Preferences(defaults: try temporaryDefaults())
        settings.choose(.standard) { _ in true }
        for duringShow in [true, false] {
            let surface = FakeSurface()
            let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()), shield: surface, play: { _ in XCTFail() })
            var endings: [LockController.End] = []
            lock.onFinish = { endings.append($0) }
            let interrupt = { [weak lock, weak surface] in
                lock?.stop(.interrupted)
                lock?.stop()
                XCTAssertEqual(surface?.dismissals, 0)
            }
            if duringShow { surface.onShow = interrupt } else { surface.onEngage = interrupt }
            surface.onDismiss = { [weak lock] in lock?.start() }
            lock.start()
            try await waitFor { !lock.isPresenting }
            XCTAssertEqual(endings, [.interrupted])
            XCTAssertEqual(surface.dismissals, 1)
            XCTAssertNil(surface.shown)
            if duringShow { XCTAssertNil(surface.unlock) }
        }
    }

    @MainActor func testScreenNotificationOnlyEndsMismatchedSessionImmediately() async throws {
        let surface = FakeSurface()
        let settings = Preferences(defaults: try temporaryDefaults())
        settings.choose(.standard) { _ in true }
        let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()), shield: surface, play: { _ in })
        var endings: [LockController.End] = []
        lock.onFinish = { endings.append($0) }
        lock.start()
        try await waitFor { surface.shown?.active == true }
        lock.screenParametersChanged()
        XCTAssertTrue(lock.isPresenting)
        surface.screensMatch = false
        lock.screenParametersChanged()
        XCTAssertFalse(lock.isPresenting)
        lock.screenParametersChanged()
        XCTAssertEqual(surface.dismissals, 1)
        XCTAssertEqual(endings, [.interrupted])
    }

    @MainActor func testFocusLossAndScreenChangesReleaseSilentlyWhenMuted() async throws {
        let settings = Preferences(defaults: try temporaryDefaults())
        settings.choose(.standard) { _ in true }
        settings.sound = false
        settings.limit = .five
        for changeFocus in [true, false] {
            let surface = FakeSurface()
            let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()), shield: surface, play: { _ in XCTFail() })
            lock.start()
            try await waitFor { surface.shown?.seconds == 300 }
            if changeFocus { surface.hasFocus = false } else { surface.screensMatch = false }
            try await waitFor { !lock.isPresenting }
            XCTAssertEqual(surface.dismissals, 1)
            XCTAssertFalse(lock.isPresenting)
        }
    }

    @MainActor func testCancelledActivationDoesNotResumeOrMakeSound() async throws {
        let surface = FakeSurface()
        surface.hasFocus = false
        let settings = Preferences(defaults: try temporaryDefaults())
        settings.choose(.standard) { _ in true }
        let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()), shield: surface, play: { _ in XCTFail() })
        lock.start()
        await Task.yield()
        lock.stop()
        surface.hasFocus = true
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(lock.isPresenting)
        XCTAssertNil(surface.shown)
        XCTAssertEqual(surface.dismissals, 1)
    }

    @MainActor func testFailedActivationClearsOverlayWithoutLockSound() async throws {
        let surface = FakeSurface()
        surface.canEngage = false
        let settings = Preferences(defaults: try temporaryDefaults())
        settings.choose(.standard) { _ in true }
        let lock = LockController(preferences: settings, access: AccessStore(defaults: try temporaryDefaults()), shield: surface, play: { _ in XCTFail() })
        var failure: LockController.End?
        lock.onFinish = { failure = $0 }
        lock.start()
        try await waitFor { failure != nil }
        XCTAssertEqual(failure, .activationFailed)
        XCTAssertEqual(surface.dismissals, 1)
        XCTAssertNil(surface.shown)
    }

    @MainActor func testAudioResourcesDecodeWithoutPlayback() async throws {
        for cue in Chimes.Cue.allCases {
            let sound = try XCTUnwrap(cue.load())
            XCTAssertTrue((0.3...0.6).contains(sound.duration))
        }
    }

    @MainActor func testShieldFramesWithoutDisplayingWindows() async throws {
        let status = ShieldStatus(shortcut: .standard)
        for screen in NSScreen.screens {
            let window = ShieldWindow(screen: screen, status: status)
            XCTAssertFalse(window.isVisible)
            XCTAssertTrue(window.canBecomeKey)
            XCTAssertFalse(window.ignoresMouseEvents)
            XCTAssertEqual(window.frame, screen.frame)
            XCTAssertTrue(window.collectionBehavior.contains(.canJoinAllSpaces))
            XCTAssertTrue(window.collectionBehavior.contains(.fullScreenAuxiliary))
        }
    }

    @MainActor func testPopoverMeasuresCurrentMenuBeforeEachOpening() throws {
        let defaults = try temporaryDefaults()
        let settings = Preferences(defaults: defaults, preferredLanguages: ["de"])
        settings.choose(.standard) { _ in true }
        let access = AccessStore(defaults: defaults)
        let popover = NSPopover()
        for page in [MenuView.Page.controls, .faq, .controls] {
            if page == .faq { settings.systemKeys.groups = .all }
            let menu = MenuView(preferences: settings, access: access, choose: { _ in }, start: {}, quit: {}, page: page)
            AppDelegate.preparePopover(popover, menu: menu)
            let expected = NSHostingView(rootView: menu).fittingSize
            XCTAssertGreaterThan(expected.height, 320)
            XCTAssertEqual(popover.contentSize, expected)
            XCTAssertFalse(popover.isShown)
        }
    }
}
