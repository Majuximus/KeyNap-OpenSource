import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem
import XCTest
@testable import InputPause

@MainActor
private final class FakeFilter: MediaFiltering {
    var isActive = false
    var permitsStart = true
    var starts = [MediaKeys]()
    var stops = 0

    func start(_ keys: MediaKeys, shortcut: Shortcut, unlock: @escaping @MainActor () -> Void) -> Bool {
        starts.append(keys)
        isActive = permitsStart
        return isActive
    }

    func stop() {
        stops += 1
        isActive = false
    }
}

final class MediaKeyTests: XCTestCase {
    @MainActor private func defaults() throws -> UserDefaults {
        let suite = "InputPauseMedia-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    @MainActor private func event(_ code: Int, phase: Int = 0x0a00,
                                  subtype: Int16 = 8, type: NSEvent.EventType = .systemDefined) throws -> NSEvent {
        try XCTUnwrap(NSEvent.otherEvent(with: type, location: .zero, modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil,
                                         subtype: subtype, data1: (code << 16) | phase, data2: -1))
    }

    @MainActor func testFilterRestrictsEveryPhaseToSelectedConsumerKeys() async throws {
        XCTAssertEqual(MediaKeys.volume.eventMask, 1 << 14)
        XCTAssertEqual(MediaKeys().eventMask, 0)
        XCTAssertEqual(MediaKeys.all.eventMask, CGEventMask(NSEvent.EventTypeMask([.keyDown, .keyUp, .flagsChanged, .systemDefined]).rawValue))
        let all = KeyGate(groups: .all, shortcut: .standard)
        let groups: [(MediaKeys, [Int])] = [
            (.volume, [0, 1, 7]), (.brightness, [2, 3, 21, 22, 23]), (.playback, [16, 17, 18, 19, 20]),
            (.shortcuts, [4, 5, 8, 9, 10, 11, 12, 13, 14, 15, 25])
        ]
        for (group, codes) in groups {
            let selected = KeyGate(groups: group, shortcut: .standard)
            let others = KeyGate(groups: MediaKeys.all.subtracting(group), shortcut: .standard)
            for code in codes {
                for phase in [0x0a00, 0x0a01, 0x0b00] {
                    let original = try event(code, phase: phase)
                    let cg = try XCTUnwrap(original.cgEvent)
                    let key = try XCTUnwrap(NSEvent(cgEvent: cg))
                    XCTAssertEqual(all.decide(key), .block)
                    XCTAssertEqual(selected.decide(key), .block)
                    XCTAssertEqual(others.decide(key), .pass)
                }
            }
        }
        for code in [Int(NX_POWER_KEY), 99] {
            XCTAssertEqual(all.decide(try event(code)), .pass)
        }
        XCTAssertEqual(all.decide(try event(16, phase: 0x0b00)), .pass)
        XCTAssertEqual(all.decide(try event(0, subtype: 0)), .pass)
        XCTAssertEqual(all.decide(try event(0, type: .applicationDefined)), .pass)
        XCTAssertEqual(all.decide(try event(0, subtype: 1)), .pass)
        XCTAssertEqual(all.decide(try event(0, subtype: 10)), .block)
    }

    @MainActor private func key(_ code: Int, _ flags: NSEvent.ModifierFlags = [],
                                _ type: NSEvent.EventType = .keyDown, repeatKey: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                                     windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                     isARepeat: repeatKey, keyCode: UInt16(code)))
    }

    @MainActor func testAllKeysBlocksOtherShortcutsAndUnlocksOnlyOnMatchingRelease() throws {
        for chord in [Shortcut.standard, Shortcut(code: UInt16(kVK_F7), modifiers: 0, key: "F7")] {
            let gate = KeyGate(groups: .all, shortcut: chord)
            XCTAssertEqual(gate.decide(try key(kVK_ANSI_S, [.command])), .block)
            XCTAssertEqual(gate.decide(try key(kVK_ANSI_S, [], .keyUp)), .block)
            XCTAssertEqual(gate.decide(try key(kVK_Escape)), .block)
            XCTAssertEqual(gate.decide(try key(kVK_Escape, [], .keyUp)), .block)
            XCTAssertEqual(gate.decide(try key(kVK_ANSI_X, [], .keyUp)), .pass)
            XCTAssertEqual(gate.decide(try key(kVK_Escape, [.command, .option])), .pass)
            XCTAssertEqual(gate.decide(try key(kVK_ANSI_Q, [.control, .command])), .pass)
            let flags = NSEvent.ModifierFlags(rawValue: chord.modifiers)
            XCTAssertEqual(gate.decide(try key(Int(chord.code), flags)), .block)
            XCTAssertEqual(gate.decide(try key(Int(chord.code), flags, repeatKey: true)), .block)
            XCTAssertEqual(gate.decide(try key(Int(chord.code), [], .keyUp)), .unlock)
            XCTAssertEqual(gate.decide(try key(Int(chord.code), [], .keyUp)), .pass)
        }
    }

    @MainActor func testModifiersAndFunctionKeysRespectSelection() throws {
        let gate = KeyGate(groups: .all, shortcut: .standard)
        let mediaOnly = KeyGate(groups: .playback, shortcut: .standard)
        for (code, flag) in [(kVK_Shift, NSEvent.ModifierFlags.shift), (kVK_Function, .function),
                             (kVK_Command, .command), (kVK_Option, .option), (kVK_Control, .control)] {
            let press = try key(code, flag, .flagsChanged)
            XCTAssertEqual(gate.decide(press), .block)
            XCTAssertEqual(gate.decide(try key(code, [], .flagsChanged)), .pass)
            XCTAssertEqual(mediaOnly.decide(press), .pass)
        }
        for code in [kVK_F1, kVK_F12, kVK_F20, kVK_Space, kVK_ANSI_KeypadEnter] {
            XCTAssertEqual(gate.decide(try key(code)), .block)
            XCTAssertEqual(gate.decide(try key(code, [], .keyUp)), .block)
        }
    }

    @MainActor func testSelectionsPersistAndNoPermissionIsNeededForStandardMode() async throws {
        let defaults = try defaults()
        let filter = FakeFilter()
        let access = SystemKeyAccess(defaults: defaults, filter: filter, preflight: { false })
        access.refreshPermission()
        XCTAssertEqual(access.groups, .all)
        XCTAssertEqual(access.summary(in: .english), "No access")
        XCTAssertFalse(access.beginFiltering(shortcut: .standard, unlock: {}))
        XCTAssertTrue(filter.starts.isEmpty)
        access.groups.remove(.brightness)
        XCTAssertEqual(SystemKeyAccess(defaults: defaults).groups, [.volume, .playback, .shortcuts])
        access.groups = []
        XCTAssertEqual(access.summary(in: .german), "Aus")
        XCTAssertFalse(access.beginFiltering(shortcut: .standard, unlock: {}))
        XCTAssertTrue(access.filterIntact())
        access.endFiltering()
        XCTAssertTrue(filter.starts.isEmpty)
        XCTAssertEqual(SystemKeyAccess(defaults: defaults).groups, [])
        defaults.set(-1, forKey: "mediaKeys")
        XCTAssertEqual(SystemKeyAccess(defaults: defaults).groups, .all)
    }

    @MainActor func testFirstLaunchRequestsOnceAndKeepsManualSetupAfterDenial() throws {
        let defaults = try defaults()
        var prompts = 0
        var settingsOpened = 0
        func launch() -> SystemKeyAccess {
            let access = SystemKeyAccess(defaults: defaults, preflight: { false },
                                         prompt: { prompts += 1 }, openSettings: { settingsOpened += 1 })
            access.refreshPermission()
            access.requestPermissionOnFirstLaunch()
            return access
        }

        let first = launch()
        XCTAssertEqual(first.groups, .all)
        XCTAssertEqual(first.issue, .missingPermission)
        XCTAssertEqual(prompts, 1)
        first.requestPermissionOnFirstLaunch()
        let second = launch()
        second.refreshPermission()
        XCTAssertEqual(prompts, 1)
        XCTAssertEqual(settingsOpened, 0)
        XCTAssertEqual(second.issue, .missingPermission)
        second.requestPermission(openSettingsIfNeeded: true)
        XCTAssertEqual(prompts, 2)
        XCTAssertEqual(settingsOpened, 1)
    }

    @MainActor func testExistingPermissionSkipsFirstPromptAndRevocationOnlyWarns() throws {
        let defaults = try defaults()
        let access = SystemKeyAccess(defaults: defaults, preflight: { true },
                                     prompt: { XCTFail() }, openSettings: { XCTFail() })
        access.requestPermissionOnFirstLaunch()
        XCTAssertTrue(access.permissionGranted)
        let next = SystemKeyAccess(defaults: defaults, preflight: { false },
                                   prompt: { XCTFail() }, openSettings: { XCTFail() })
        next.refreshPermission()
        next.requestPermissionOnFirstLaunch()
        XCTAssertEqual(next.issue, .missingPermission)
    }

    @MainActor func testAccessibilityGrantClearsWarningEvenWhenPostEventPreflightStaysFalse() throws {
        var trusted = false
        let filter = FakeFilter()
        let access = SystemKeyAccess(defaults: try defaults(), filter: filter, preflight: {
            SystemKeyAccess.hasFilterAccess(accessibility: { trusted }, postEvents: { false })
        }, prompt: { XCTFail() }, openSettings: { XCTFail() })
        access.groups = [.volume, .brightness]
        access.refreshPermission()
        XCTAssertEqual(access.issue, .missingPermission)

        trusted = true
        access.refreshPermission()
        XCTAssertNil(access.issue)
        XCTAssertEqual(access.summary(in: .german), "2 von 4")
        access.requestPermission(openSettingsIfNeeded: true)
        XCTAssertTrue(filter.starts.isEmpty)
        XCTAssertTrue(access.beginFiltering(shortcut: .standard, unlock: {}))
        XCTAssertEqual(filter.starts, [[.volume, .brightness]])
        XCTAssertTrue(access.filterIntact())

        trusted = false
        XCTAssertFalse(access.filterIntact())
        access.endFiltering()
        XCTAssertEqual(access.issue, .missingPermission)
        XCTAssertEqual(access.groups, [.volume, .brightness])
    }

    @MainActor func testEitherGrantSkipsPromptButDoesNotGuaranteeFilterStart() throws {
        for (trusted, postEvents) in [(true, false), (false, true), (true, true)] {
            let filter = FakeFilter()
            filter.permitsStart = false
            let access = SystemKeyAccess(defaults: try defaults(), filter: filter, preflight: {
                SystemKeyAccess.hasFilterAccess(accessibility: { trusted }, postEvents: { postEvents })
            }, prompt: { XCTFail() }, openSettings: { XCTFail() })
            access.requestPermissionOnFirstLaunch()
            XCTAssertNil(access.issue)
            XCTAssertFalse(access.beginFiltering(shortcut: .standard, unlock: {}))
            XCTAssertEqual(access.issue, .filterFailed)
            XCTAssertFalse(filter.isActive)
        }
    }

    @MainActor func testAccessRequestWaitsForMacOSAndPreservesSavedSelection() throws {
        let defaults = try defaults()
        defaults.set(MediaKeys.volume.rawValue, forKey: "mediaKeys")
        var granted = false
        var prompts = 0
        var settingsOpened = 0
        let access = SystemKeyAccess(defaults: defaults, filter: FakeFilter(), preflight: { granted },
                                     prompt: { prompts += 1 }, openSettings: { settingsOpened += 1 })
        access.refreshPermission()
        XCTAssertEqual(access.issue, .missingPermission)
        XCTAssertFalse(access.beginFiltering(shortcut: .standard, unlock: {}))
        XCTAssertEqual(prompts, 0)
        access.requestPermissionOnFirstLaunch()
        XCTAssertEqual(prompts, 1)
        XCTAssertEqual(settingsOpened, 0)
        XCTAssertEqual(access.issue, .missingPermission)
        XCTAssertEqual(access.summary(in: .german), "Zugriff fehlt")
        access.requestPermission(openSettingsIfNeeded: true)
        XCTAssertEqual(settingsOpened, 1)
        XCTAssertFalse(access.permissionGranted)
        granted = true
        access.refreshPermission()
        XCTAssertNil(access.issue)
        XCTAssertEqual(access.summary(in: .german), "1 von 4")
        access.requestPermission(openSettingsIfNeeded: true)
        XCTAssertEqual(prompts, 2)
        XCTAssertEqual(settingsOpened, 1)
        granted = false
        access.refreshPermission()
        XCTAssertEqual(access.issue, .missingPermission)
        XCTAssertEqual(SystemKeyAccess(defaults: defaults).groups, .volume)
        XCTAssertEqual(prompts, 2)
    }

    @MainActor func testStandardOnlyNeverPromptsUntilAGroupIsEnabled() async throws {
        let defaults = try defaults()
        var granted = false
        var prompts = 0
        let access = SystemKeyAccess(defaults: defaults, filter: FakeFilter(), preflight: { granted },
                                     prompt: { prompts += 1 }, openSettings: { XCTFail() })
        access.groups = []
        access.requestPermissionOnFirstLaunch()
        XCTAssertNil(access.issue)
        let preferences = Preferences(defaults: defaults, systemKeys: access)
        preferences.choose(.standard) { _ in true }
        let surface = FakeSurface()
        let lock = LockController(preferences: preferences, access: AccessStore(defaults: defaults),
                                  shield: surface, play: { _ in })
        lock.start()
        try await wait { surface.shown?.active == true }
        XCTAssertEqual(surface.shown?.mode, .standard)
        XCTAssertEqual(surface.shown?.title, preferences.language.text(.locked))
        surface.unlock?()
        XCTAssertEqual(prompts, 0)
        access.setGroup(.brightness, enabled: true)
        XCTAssertEqual(prompts, 1)
        XCTAssertEqual(access.issue, .missingPermission)
        XCTAssertEqual(access.groups, .brightness)
        granted = true
        access.refreshPermission()
        access.setGroup(.volume, enabled: true)
        access.setGroup(.brightness, enabled: false)
        XCTAssertEqual(access.groups, .volume)
        XCTAssertEqual(prompts, 1)
        XCTAssertNil(access.issue)
    }

    @MainActor func testImmediateAccessGrantSkipsSettings() throws {
        var granted = false
        let access = SystemKeyAccess(defaults: try defaults(), preflight: { granted },
                                     prompt: { granted = true }, openSettings: { XCTFail() })
        access.requestPermission(openSettingsIfNeeded: true)
        XCTAssertTrue(access.permissionGranted)
        XCTAssertNil(access.issue)
        XCTAssertEqual(access.summary(in: .german), "Alle")
    }

    @MainActor private func wait(until done: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(2)
        while !done(), .now < limit { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done())
    }

    @MainActor func testUnlimitedForegroundSessionsCleanUpAndNeverUseStoreCounter() async throws {
        let defaults = try defaults()
        let filter = FakeFilter()
        let access = SystemKeyAccess(defaults: defaults, filter: filter, preflight: { true })
        access.refreshPermission()
        access.groups = [.volume, .playback]
        let settings = Preferences(defaults: defaults, systemKeys: access)
        settings.choose(.standard) { _ in true }
        let surface = FakeSurface()
        let lock = LockController(preferences: settings, access: AccessStore(defaults: defaults), shield: surface, play: { _ in })
        for count in 1...12 {
            lock.start()
            try await wait { surface.shown?.active == true }
            XCTAssertEqual(surface.shown?.mode, .extended)
            XCTAssertTrue(filter.isActive)
            XCTAssertEqual(filter.starts.last, [.volume, .playback])
            if count.isMultiple(of: 2) { lock.stop(.interrupted) } else { surface.unlock?() }
            lock.stop()
            XCTAssertFalse(filter.isActive)
            XCTAssertEqual(filter.stops, count)
            XCTAssertNil(defaults.object(forKey: "remaining"))
        }
        XCTAssertEqual(filter.starts.count, 12)
    }

    @MainActor func testStandardLockWithoutAccessOrAfterFailedStartRetriesNextTime() async throws {
        for denied in [true, false] {
            let defaults = try defaults()
            let filter = FakeFilter()
            filter.permitsStart = denied
            var permission = !denied
            let access = SystemKeyAccess(defaults: defaults, filter: filter, preflight: { permission })
            let settings = Preferences(defaults: defaults, systemKeys: access)
            settings.choose(.standard) { _ in true }
            let surface = FakeSurface()
            let store = AccessStore(defaults: defaults)
            let lock = LockController(preferences: settings, access: store, shield: surface, play: { _ in })
            lock.start()
            try await wait { surface.shown?.active == true }
            XCTAssertEqual(surface.shown?.mode, .limited)
            XCTAssertEqual(surface.shown?.title, settings.language.extended(.standardOnly))
            XCTAssertFalse(filter.isActive)
            XCTAssertEqual(filter.starts, denied ? [] : [.all])
            XCTAssertEqual(access.filterFailed, !denied)
            XCTAssertEqual(access.issue, denied ? .missingPermission : .filterFailed)
            XCTAssertEqual(access.summary(in: .german), denied ? "Zugriff fehlt" : "Nicht bereit")
            XCTAssertEqual(access.groups, .all)
            XCTAssertNil(defaults.object(forKey: "remaining"))
            // A new grant must never elevate an existing standard lock.
            permission = true
            filter.permitsStart = true
            access.refreshPermission()
            XCTAssertTrue(access.permissionGranted)
            XCTAssertTrue(access.filterIntact())
            XCTAssertFalse(filter.isActive)
            XCTAssertEqual(surface.shown?.mode, .limited)
            surface.unlock?()
            XCTAssertFalse(lock.isPresenting)
            lock.start()
            try await wait { surface.shown?.active == true }
            XCTAssertTrue(filter.isActive)
            XCTAssertEqual(surface.shown?.mode, .extended)
            XCTAssertEqual(access.summary(in: .german), "Alle")
            XCTAssertFalse(access.filterFailed)
            surface.unlock?()
            XCTAssertEqual(surface.dismissals, 2)
            XCTAssertFalse(filter.isActive)
        }
    }

    @MainActor func testPermissionChangesBetweenMenuAndLockAreRespected() throws {
        let defaults = try defaults()
        let filter = FakeFilter()
        var permission = false
        let access = SystemKeyAccess(defaults: defaults, filter: filter, preflight: { permission })
        access.groups = .volume
        access.refreshPermission()
        XCTAssertEqual(access.summary(in: .english), "No access")
        permission = true
        XCTAssertTrue(access.beginFiltering(shortcut: .standard, unlock: {}))
        XCTAssertEqual(filter.starts, [.volume])
        XCTAssertEqual(access.summary(in: .english), "1 of 4")
        access.endFiltering()
        permission = false
        XCTAssertFalse(access.beginFiltering(shortcut: .standard, unlock: {}))
        XCTAssertEqual(filter.starts, [.volume])
        XCTAssertTrue(access.filterIntact())
        XCTAssertFalse(access.permissionGranted)
        XCTAssertFalse(access.filterFailed)
        XCTAssertEqual(access.groups, .volume)
    }

    @MainActor func testActiveFilterLossEndsExtendedLock() async throws {
        for revoke in [true, false] {
            let defaults = try defaults()
            let filter = FakeFilter()
            var permission = true
            let access = SystemKeyAccess(defaults: defaults, filter: filter, preflight: { permission })
            let settings = Preferences(defaults: defaults, systemKeys: access)
            settings.choose(.standard) { _ in true }
            let surface = FakeSurface()
            let store = AccessStore(defaults: defaults)
            let lock = LockController(preferences: settings, access: store, shield: surface, play: { _ in })
            var reason: LockController.End?
            lock.onFinish = { reason = $0 }
            lock.start()
            try await wait { surface.shown?.active == true }
            XCTAssertEqual(surface.shown?.mode, .extended)
            if revoke { permission = false } else { filter.isActive = false }
            try await wait { !lock.isPresenting }
            XCTAssertEqual(reason, .mediaUnavailable)
            XCTAssertEqual(surface.dismissals, 1)
            XCTAssertFalse(filter.isActive)
            XCTAssertEqual(filter.stops, 1)
            XCTAssertTrue(access.filterFailed)
            XCTAssertEqual(access.permissionGranted, !revoke)
            XCTAssertEqual(access.issue, revoke ? .missingPermission : .filterFailed)
        }
    }
}
