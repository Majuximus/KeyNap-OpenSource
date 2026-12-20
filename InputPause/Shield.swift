import SwiftUI

@MainActor
final class ShieldStatus: ObservableObject {
    enum Mode { case standard, limited, extended }

    @Published var active = false
    @Published var seconds: Int?
    @Published var mode: Mode = .standard
    let shortcut: Shortcut
    let language: AppLanguage

    var title: String {
        guard active else { return language.text(.locking) }
        switch mode {
        case .standard: return language.text(.locked)
        case .limited: return language.extended(.standardOnly)
        case .extended: return language.extended(.extendedLock)
        }
    }

    init(shortcut: Shortcut, language: AppLanguage = .english) {
        self.language = language
        self.shortcut = shortcut
    }
}

struct ShieldBadge: View {
    @ObservedObject var status: ShieldStatus

    var body: some View {
        let limited = status.active && status.mode == .limited
        VStack(spacing: 5) {
            HStack(spacing: 12) {
                Image(systemName: limited ? "lock.trianglebadge.exclamationmark.fill" : "lock.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(limited ? Color.yellow : .mint)
                    .accessibilityHidden(true)
                Text(status.title).fontWeight(.medium)
                if status.active {
                    if let time = status.seconds {
                        Text(String(format: "%02d:%02d", time / 60, time % 60))
                            .monospacedDigit().foregroundStyle(.white.opacity(0.82))
                    }
                    Divider().overlay(.white.opacity(0.2)).frame(height: 17)
                    Text(status.shortcut.label(in: status.language))
                        .accessibilityLabel(status.language.text(.unlockWith, status.shortcut.spoken(in: status.language)))
                }
            }
            if limited {
                Text(status.language.extended(.consequences))
                    .font(.system(size: 13)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(Color(red: 0.06, green: 0.15, blue: 0.17).opacity(0.96),
                    in: RoundedRectangle(cornerRadius: 19))
        .overlay(RoundedRectangle(cornerRadius: 19).stroke(.white.opacity(0.21), lineWidth: 1))
        .shadow(color: .black.opacity(0.17), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
final class ShieldWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(screen: NSScreen, status: ShieldStatus) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isRestorable = false
        isMovable = false
        isOpaque = false
        hasShadow = false
        animationBehavior = .none
        ignoresMouseEvents = false
        // Every pixel must participate in hit testing, even over a playing video.
        backgroundColor = .black.withAlphaComponent(0.025)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary,
                              .stationary, .ignoresCycle]
        let badge = NSHostingView(rootView: ShieldBadge(status: status))
        badge.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        content.addSubview(badge)
        NSLayoutConstraint.activate([
            badge.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            badge.topAnchor.constraint(equalTo: content.topAnchor,
                                       constant: max(24, screen.safeAreaInsets.top + 10)),
            badge.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -20)
        ])
        contentView = content
        setFrame(screen.frame, display: false)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// All effects that change the desktop are scoped to one foreground session.
@MainActor
protocol LockSurface: AnyObject {
    var hasFocus: Bool { get }
    var screensMatch: Bool { get }
    func show(_ status: ShieldStatus)
    func engage(unlock: @escaping @MainActor () -> Void) -> Bool
    func dismiss()
}

/// One local monitor owns one press, independent of previous sessions.
@MainActor
final class LocalShortcutPress {
    private let shortcut: Shortcut
    private var awaitingRelease = false

    init(_ shortcut: Shortcut) { self.shortcut = shortcut }

    func released(by event: NSEvent) -> Bool {
        guard event.type == .keyDown || event.type == .keyUp,
              event.keyCode == shortcut.code else { return false }
        if event.type == .keyDown {
            // A new physical press supersedes a lost key-up, even if its
            // modifiers are different. Auto-repeat is still the same press.
            if !event.isARepeat { awaitingRelease = shortcut.matches(event) }
            return false
        }
        defer { awaitingRelease = false }
        return awaitingRelease
    }
}

@MainActor
final class Shield: LockSurface {
    private var windows: [ShieldWindow] = []
    private var previousOptions: NSApplication.PresentationOptions?
    private var monitor: Any?
    private var shortcut = Shortcut.standard
    private var cursorDetached = false

    var hasFocus: Bool {
        NSApp.isActive && windows.contains { $0.isKeyWindow } && windows.allSatisfy { $0.isVisible && $0.isOnActiveSpace }
    }

    var screensMatch: Bool {
        // A different enumeration order does not change screen coverage.
        var frames = NSScreen.screens.map(\.frame)
        guard windows.count == frames.count else { return false }
        for window in windows {
            guard let index = frames.firstIndex(of: window.frame) else { return false }
            frames.remove(at: index)
        }
        return true
    }

    func show(_ status: ShieldStatus) {
        shortcut = status.shortcut
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        windows = NSScreen.screens.map { ShieldWindow(screen: $0, status: status) }
        NSApp.activate()
        for window in windows.dropFirst() { window.orderFront(nil) }
        windows.first?.makeKeyAndOrderFront(nil)
    }

    func engage(unlock: @escaping @MainActor () -> Void) -> Bool {
        guard hasFocus else { return false }
        // Carbon usually handles the shortcut. Recognize the identical chord if
        // macOS instead delivers it as ordinary local events to a shield window.
        let press = LocalShortcutPress(shortcut)
        monitor = NSEvent.addLocalMonitorForEvents(matching: LockSession.blocked) { event in
            MainActor.assumeIsolated {
                if press.released(by: event) { unlock() }
            }
            return nil
        }
        guard monitor != nil else { return false }
        previousOptions = NSApp.presentationOptions
        var options: NSApplication.PresentationOptions = [
            .hideDock, .hideMenuBar, .disableProcessSwitching, .disableHideApplication
        ]
        #if compiler(>=6.4)
        if #available(macOS 27, *) { options.insert(.disableScreenCornerInteractions) }
        #endif
        NSApp.presentationOptions = options
        cursorDetached = CGAssociateMouseAndMouseCursorPosition(0) == .success
        if cursorDetached { NSCursor.hide() }
        return true
    }

    func dismiss() {
        if cursorDetached {
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
            cursorDetached = false
        }
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if let previousOptions {
            NSApp.presentationOptions = previousOptions
            self.previousOptions = nil
        }
        for window in windows { window.orderOut(nil) }
        windows.removeAll()
    }
}
