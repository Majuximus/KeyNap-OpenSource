import SwiftUI
import XCTest
@testable import InputPause

final class CommunityAppearanceTests: XCTestCase {
    @MainActor func testCommunityBundleAndLocalizations() throws {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "org.example.InputPause")
        XCTAssertEqual(AppDelegate.displayName, "Input Pause")
        for key in ["CFBundleName", "CFBundleExecutable"] {
            XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: key) as? String, "Input Pause")
        }
        for language in AppLanguage.allCases {
            let folder = try XCTUnwrap(Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"))
            let data = try Data(contentsOf: folder.appendingPathComponent("Extended.strings"))
            let table = try PropertyListDecoder().decode([String: String].self, from: data)
            XCTAssertEqual(Set(table.keys), Set(ExtendedText.allCases.map(\.rawValue)))
            for key in ExtendedText.allCases {
                XCTAssertEqual(language.extended(key), table[key.rawValue])
                XCTAssertFalse(language.extended(key).isEmpty)
            }
            let policy = MenuView.policy(in: language)
            XCTAssertTrue(policy.hasPrefix(language == .german ? "# Datenschutz bei Input Pause" : "# Input Pause Privacy Policy"))
        }
    }

    @MainActor func testMenusAndExtendedBadgeOffscreen() throws {
        let suite = "InputPauseCommunityScreenshots-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for language in AppLanguage.allCases {
            let status = ShieldStatus(shortcut: .standard, language: language)
            status.active = true
            status.seconds = 60
            for scheme in [ColorScheme.light, .dark] {
                let prefix = "Community-\(language.rawValue)-\(scheme == .light ? "light" : "dark")"
                for granted in [false, true] {
                    let access = AccessStore(defaults: defaults)
                    let systemKeys = SystemKeyAccess(defaults: defaults, preflight: { granted })
                    systemKeys.refreshPermission()
                    let menuSettings = Preferences(defaults: defaults, preferredLanguages: [language.rawValue], systemKeys: systemKeys)
                    menuSettings.choose(.standard) { _ in true }
                    XCTAssertEqual(systemKeys.permissionGranted, granted)
                    let pages: [MenuView.Page] = granted ? [.controls, .media, .info, .privacy, .faq] : [.controls, .media]
                    for page in pages {
                        let view = MenuView(preferences: menuSettings, access: access, choose: { _ in },
                                            start: { XCTFail() }, quit: {}, page: page)
                            .background(Color(nsColor: .windowBackgroundColor))
                        let name = "\(prefix)-\(page)-\(granted ? "ready" : "setup")"
                        let size = try snapshot(view, name, scheme)
                        XCTAssertEqual(size.width, 342, accuracy: 1, name)
                        XCTAssertLessThan(size.height, 640, name)
                    }
                }
                status.mode = .extended
                let badge = try snapshot(ShieldBadge(status: status).padding(14), "\(prefix)-badge", scheme)
                XCTAssertLessThan(badge.height, 80)
                status.mode = .limited
                let warning = try snapshot(ShieldBadge(status: status).padding(14), "\(prefix)-limited", scheme)
                XCTAssertLessThan(warning.height, 110)
            }
        }
    }

    @MainActor func testAccessWarningFitsTheSeparateWindow() async throws {
        let suite = "InputPauseWindow-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var granted = false
        let keys = SystemKeyAccess(defaults: defaults, preflight: { granted },
                                   prompt: { XCTFail() }, openSettings: { XCTFail() })
        let preferences = Preferences(defaults: defaults, preferredLanguages: ["de"], systemKeys: keys)
        preferences.choose(.standard) { _ in true }
        let menu = MenuView(preferences: preferences, access: AccessStore(defaults: defaults),
                            choose: { _ in }, start: { XCTFail() }, quit: {})
        let window = AppDelegate.makeMenuWindow(menu: menu)
        let host = try XCTUnwrap(window.contentViewController)
        window.appearance = NSAppearance(named: .darkAqua)
        // Let AppKit complete the first layout without taking focus or showing a window.
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        let deadline = ContinuousClock.now + .seconds(2)
        while host.view.bounds.height + 1 < host.view.fittingSize.height && .now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        host.view.layoutSubtreeIfNeeded()
        XCTAssertFalse(window.isKeyWindow)
        XCTAssertEqual(host.view.bounds.width, 342, accuracy: 1)
        XCTAssertGreaterThanOrEqual(host.view.bounds.height + 1, host.view.fittingSize.height)
        XCTAssertEqual(keys.issue, .missingPermission)
        try attach(host.view, frame: host.view.bounds, name: "Community-de-window-setup")

        // Change only the simulated macOS result. The open menu's task must
        // remove and restore the warning without reopening the window.
        let warningHeight = host.view.fittingSize.height
        for allowed in [true, false] {
            granted = allowed
            let deadline = ContinuousClock.now + .seconds(4)
            while .now < deadline {
                host.view.layoutSubtreeIfNeeded()
                let delta = warningHeight - host.view.fittingSize.height
                if keys.permissionGranted == allowed && (allowed ? delta > 44 : abs(delta) < 1) { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(keys.issue, allowed ? nil : .missingPermission)
            if allowed {
                XCTAssertLessThan(host.view.fittingSize.height, warningHeight - 44)
            } else {
                XCTAssertEqual(host.view.fittingSize.height, warningHeight, accuracy: 1)
            }
            try attach(host.view, frame: host.view.bounds, name: allowed ? "Community-de-window-ready" : "Community-de-window-revoked")
        }
    }

    @MainActor private func snapshot(_ view: some View, _ name: String, _ scheme: ColorScheme) throws -> NSSize {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme))
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try attach(host, frame: frame, name: name)
        return size
    }

    @MainActor private func attach(_ host: NSView, frame: NSRect, name: String) throws {
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: frame))
        host.cacheDisplay(in: frame, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name + ".png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
