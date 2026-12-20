import Carbon.HIToolbox
import SwiftUI
import XCTest
@testable import InputPause

final class PauseDesignTests: XCTestCase {
    @MainActor func testPauseScenesAndNoninteractivePanel() throws {
        for pose in [PauseState.closed, .open] {
            let size = try snapshot(PauseScene(pose: pose), name: "Pause-\(pose)", scheme: .dark)
            XCTAssertEqual(size, NSSize(width: 242, height: 174))
        }
        for screen in NSScreen.screens {
            let panel = PausePanel(pose: .opening, screen: screen)
            XCTAssertFalse(panel.isVisible)
            XCTAssertFalse(panel.canBecomeKey)
            XCTAssertFalse(panel.canBecomeMain)
            XCTAssertTrue(panel.ignoresMouseEvents)
            XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
            XCTAssertTrue(screen.frame.contains(panel.frame))
            XCTAssertFalse(panel.canHide)
            XCTAssertFalse(panel.hidesOnDeactivate)
        }
    }

    @MainActor private func preferences(_ defaults: UserDefaults, language: AppLanguage = .german,
                                        granted: Bool = false, loginStatus: LoginItem.Status = .notRegistered) -> Preferences {
        let keys = SystemKeyAccess(defaults: defaults, preflight: { granted },
                                   prompt: { XCTFail("Unexpected access request") },
                                   openSettings: { XCTFail("Unexpected settings request") })
        keys.refreshPermission()
        let loginItem = LoginItem(readStatus: { loginStatus }, setRegistration: { _ in XCTFail() },
                                  openSettings: { XCTFail() })
        return Preferences(defaults: defaults, preferredLanguages: [language.rawValue], systemKeys: keys,
                           loginItem: loginItem)
    }

    @MainActor func testStartupPreferenceIsOptInAndPersistsAcrossLaunches() throws {
        let suite = "InputPauseStartup-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = preferences(defaults)
        XCTAssertFalse(settings.startMinimized)
        settings.startMinimized = true
        let reopened = preferences(defaults)
        XCTAssertTrue(reopened.startMinimized)
        reopened.startMinimized = false
        XCTAssertFalse(preferences(defaults).startMinimized)
    }

    func testOnlyLaunchHonorsStartMinimizedAndOnlyStatusItemUsesPopover() {
        for hasAnchor in [false, true] {
            XCTAssertEqual(MenuRequest.launch.presentation(startMinimized: false, hasAnchor: hasAnchor), .window)
            XCTAssertEqual(MenuRequest.launch.presentation(startMinimized: true, hasAnchor: hasAnchor), .menuBarOnly)
            for minimized in [false, true] {
                XCTAssertEqual(MenuRequest.open.presentation(startMinimized: minimized, hasAnchor: hasAnchor), .window)
                XCTAssertEqual(MenuRequest.statusItem.presentation(startMinimized: minimized, hasAnchor: hasAnchor),
                               hasAnchor ? .popover : .window)
            }
        }
    }

    @MainActor func testUpgradeFromCompactKeepsExistingSettingsAndShowsStandard() throws {
        let suite = "InputPauseUpgrade-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let chord = Shortcut(code: UInt16(kVK_Space),
                             modifiers: NSEvent.ModifierFlags([.command, .option, .shift, .control]).rawValue,
                             key: "Leertaste")
        defaults.set("compact", forKey: "menuDesign")
        defaults.set("de", forKey: "appLanguage")
        defaults.set(60, forKey: "lockMinutes")
        defaults.set(false, forKey: "playSounds")
        defaults.set(0, forKey: "mediaKeys")
        defaults.set(try JSONEncoder().encode(chord), forKey: "shortcut")
        defaults.set(true, forKey: "didCheckExtendedLockOnLaunch")
        defaults.set(3, forKey: "remaining")
        let settings = preferences(defaults, language: .english, granted: true)
        XCTAssertNil(defaults.object(forKey: "menuDesign"))
        XCTAssertFalse(settings.startMinimized)
        XCTAssertEqual(settings.language, .german)
        XCTAssertEqual(settings.limit, .sixty)
        XCTAssertFalse(settings.sound)
        XCTAssertTrue(settings.systemKeys.groups.isEmpty)
        XCTAssertEqual(settings.shortcut, chord)
        XCTAssertEqual(chord.keycaps(in: .german), ["⌃", "⌥", "⇧", "⌘", "Leertaste"])
        XCTAssertTrue(defaults.bool(forKey: "didCheckExtendedLockOnLaunch"))
        XCTAssertEqual(defaults.integer(forKey: "remaining"), 3)
        settings.choose(chord) { _ in true }
        let menu = MenuView(preferences: settings, access: AccessStore(defaults: defaults),
                            choose: { _ in }, start: { XCTFail() }, quit: {})
        let size = try snapshot(menu, name: "Long-standard", scheme: .light)
        XCTAssertEqual(size.width, 342, accuracy: 1)
        XCTAssertGreaterThan(size.height, 440)
    }

    @MainActor func testMainWindowCanReopenOnTheActiveSpace() throws {
        let suite = "InputPauseWindow-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = preferences(defaults, granted: true)
        settings.choose(.standard) { _ in true }
        let menu = MenuView(preferences: settings, access: AccessStore(defaults: defaults),
                            choose: { _ in }, start: { XCTFail() }, quit: {})
        let window = AppDelegate.makeMenuWindow(menu: menu)
        defer { window.close() }
        XCTAssertEqual(window.title, AppDelegate.displayName)
        XCTAssertTrue(window.styleMask.contains([.titled, .closable]))
        XCTAssertTrue(window.collectionBehavior.contains(.moveToActiveSpace))
        XCTAssertFalse(window.isReleasedWhenClosed)
        XCTAssertFalse(window.isRestorable)
        XCTAssertFalse(window.hidesOnDeactivate)
        XCTAssertFalse(window.isMiniaturized)
        XCTAssertTrue(window.canBecomeKey)
        let view = try XCTUnwrap(window.contentView)
        XCTAssertEqual(view.frame.width, 342, accuracy: 1)
        XCTAssertEqual(view.frame.height, view.fittingSize.height, accuracy: 1)
    }

    @MainActor func testStandardOffscreenWithAndWithoutAccess() throws {
        let suite = "InputPauseDesignSnapshots-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let edition = "Community"
        let maximumHeight: CGFloat = 640

        let access = AccessStore(defaults: defaults)
        XCTAssertTrue(access.canLock)
        for language in AppLanguage.allCases {
            for granted in [false, true] {
                let settings = preferences(defaults, language: language, granted: granted,
                                           loginStatus: granted ? .enabled : .notRegistered)
                settings.choose(.standard) { _ in true }
                XCTAssertTrue(settings.ready)
                XCTAssertEqual(settings.language, language)
                XCTAssertEqual(settings.systemKeys.issue, granted ? nil : .missingPermission)
                for page in [MenuView.Page.controls, .settings] {
                    settings.startMinimized = granted
                    let view = MenuView(preferences: settings, access: access, choose: { _ in },
                                        start: { XCTFail("Unexpected lock") }, quit: {}, page: page)
                        .background(Color(nsColor: .windowBackgroundColor))
                    for scheme in [ColorScheme.light, .dark] {
                        let name = "\(edition)-\(language.rawValue)-standard-\(scheme)-\(page)-\(granted ? "ready" : "denied")"
                        let size = try snapshot(view, name: name, scheme: scheme)
                        XCTAssertEqual(size.width, 342, accuracy: 1, name)
                        XCTAssertGreaterThan(size.height, 0, name)
                        XCTAssertLessThanOrEqual(size.height, maximumHeight, name)
                    }
                }
            }
        }
    }

    @MainActor func testLoginApprovalFitsSettingsInBothLanguages() throws {
        let suite = "InputPauseLoginApproval-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for language in AppLanguage.allCases {
            let settings = preferences(defaults, language: language, granted: true, loginStatus: .requiresApproval)
            settings.choose(.standard) { _ in true }
            settings.startMinimized = true
            let view = MenuView(preferences: settings, access: AccessStore(defaults: defaults),
                                choose: { _ in }, start: { XCTFail() }, quit: {}, page: .settings)
            let size = try snapshot(view, name: "Login-approval-\(language.rawValue)", scheme: .dark)
            XCTAssertEqual(size.width, 342, accuracy: 1)
            XCTAssertLessThanOrEqual(size.height, 640)
        }
    }

    @MainActor private func snapshot(_ view: some View, name: String, scheme: ColorScheme) throws -> NSSize {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme))
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: frame))
        host.cacheDisplay(in: frame, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name + ".png"
        attachment.lifetime = .keepAlways
        add(attachment)
        return size
    }
}
