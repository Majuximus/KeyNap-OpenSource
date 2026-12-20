import SwiftUI

enum MenuRequest {
    case launch, open, statusItem

    enum Presentation { case window, popover, menuBarOnly }

    func presentation(startMinimized: Bool, hasAnchor: Bool) -> Presentation {
        switch self {
        case .launch: startMinimized ? .menuBarOnly : .window
        case .open: .window
        case .statusItem: hasAnchor ? .popover : .window
        }
    }
}

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let preferences = Preferences()
    private let hotKey = HotKey()
    private let access = AccessStore()
    private let animation = PauseAnimation()
    private lazy var lock = LockController(preferences: preferences, access: access)
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var menuWindow: NSWindow?

    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Input Pause"

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if NSClassFromString("XCTestCase") != nil { return }
        #endif

        // A second copy (for example in Downloads) would compete for the same
        // exclusive shortcut and write to the same preferences.
        if let identifier = Bundle.main.bundleIdentifier,
           let previous = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .first(where: { !$0.isTerminated && $0.isFinishedLaunching && $0 != .current }),
           let url = previous.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in
                Task { @MainActor in NSApp.terminate(nil) }
            }
            return
        }

        access.start()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.item = item
        item.button?.image = Self.menuBarIcon()
        item.button?.setAccessibilityLabel(Self.displayName)
        item.button?.toolTip = Self.displayName
        item.button?.target = self
        item.button?.action = #selector(toggleMenu)
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = false

        hotKey.onRelease = { [weak self] in self?.toggleLock() }
        choose(preferences.shortcut)
        lock.onTransition = { [weak self] in self?.animation.play($0) }
        lock.onFinish = { [weak self] reason in
            guard let self else { return }
            if reason != .unlocked { self.animation.dismiss() }
            self.hotKey.cancelPress()
            if reason == .mediaUnavailable {
                self.preferences.warning = .lockEnded
                self.showMenu()
                return
            }
            if reason == .activationFailed {
                self.preferences.warning = .activationFailed
                self.showMenu()
            } else if reason == .unlocked && NSApp.isActive {
                NSApp.hide(nil)
            }
        }

        NotificationCenter.default.addObserver(self, selector: #selector(languageChanged(_:)),
                                               name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(workspaceInterrupted(_:)), name: name, object: nil)
        }
        showMenu(.launch)
        preferences.systemKeys.requestPermissionOnFirstLaunch()
    }

    static func menuBarIcon() -> NSImage? {
        // Use the same symbol as the popover, independent of the system icon cache.
        let icon = NSImage(resource: .pauseMark).copy() as? NSImage
        icon?.size = NSSize(width: 20, height: 20)
        icon?.isTemplate = false
        return icon
    }

    private var menu: MenuView {
        MenuView(preferences: preferences, access: access, choose: { [weak self] in self?.choose($0) },
                 start: { [weak self] in self?.toggleLock() }, quit: { NSApp.terminate(nil) })
    }

    private func choose(_ candidate: Shortcut) {
        preferences.choose(candidate, register: hotKey.register)
    }

    @objc nonisolated private func languageChanged(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.preferences.refreshLanguage() }
    }

    @objc private func toggleMenu() {
        if popover.isShown {
            closeMenu()
        } else {
            showMenu(.statusItem)
        }
    }

    func popoverWillClose(_ notification: Notification) {
        preferences.cancelSelection()
    }

    private func closeMenu() {
        preferences.cancelSelection()
        popover.close()
        menuWindow?.orderOut(nil)
    }

    static func preparePopover(_ popover: NSPopover, menu: MenuView) {
        // AppKit anchors the initial size before SwiftUI lays out the menu.
        // A placeholder or a previous page's height can push the header offscreen.
        let host = NSHostingController(rootView: menu)
        popover.contentViewController = host
        popover.contentSize = host.view.fittingSize
    }

    static func makeMenuWindow(menu: MenuView) -> NSWindow {
        let host = NSHostingController(rootView: menu)
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable]
        window.title = displayName
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.setContentSize(host.view.fittingSize)
        window.center()
        return window
    }

    private func showMenu(_ request: MenuRequest = .open) {
        guard !lock.isPresenting else { return }
        let button = item?.button
        let target = request.presentation(startMinimized: preferences.startMinimized,
                                          hasAnchor: button?.window?.isVisible == true)
        guard target != .menuBarOnly else { return }
        animation.dismiss()
        preferences.refreshLanguage()
        preferences.systemKeys.refreshPermission()
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        NSApp.activate()
        if target == .popover, let button {
            preferences.cancelSelection()
            menuWindow?.orderOut(nil)
            Self.preparePopover(popover, menu: menu)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: button.isFlipped ? .maxY : .minY)
            if popover.isShown {
                popover.contentViewController?.view.window?.makeKey()
                return
            }
        }
        // A transient popover can close as soon as the permission prompt
        // takes focus. Launch and Finder reopen always use a regular window.
        popover.close()
        let window = menuWindow ?? Self.makeMenuWindow(menu: menu)
        menuWindow = window
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if !NSApp.isActive { window.orderFrontRegardless() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if !lock.isPresenting { preferences.systemKeys.refreshPermission() }
    }

    private func toggleLock() {
        if preferences.choosing {
            preferences.cancelSelection()
        } else if lock.isPresenting {
            lock.stop()
        } else if access.busy || !access.canLock {
            showMenu()
        } else {
            preferences.warning = nil
            animation.dismiss()
            closeMenu()
            lock.start()
        }
    }

    @objc private func workspaceInterrupted(_ notification: Notification) {
        animation.dismiss()
        interruptLock()
    }

    private func interruptLock() {
        hotKey.cancelPress()
        preferences.cancelSelection()
        if lock.isPresenting { lock.stop(.interrupted) }
    }

    func applicationWillResignActive(_ notification: Notification) {
        // A normal unlock also resigns focus. Its wake panel stays visible.
        interruptLock()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        lock.screenParametersChanged()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMenu()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        animation.dismiss()
        lock.onTransition = nil
        preferences.cancelSelection()
        hotKey.invalidate()
        lock.onFinish = nil
        lock.stop()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}
