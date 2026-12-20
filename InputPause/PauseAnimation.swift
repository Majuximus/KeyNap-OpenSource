import SwiftUI

/// A short visual cue. This panel never owns focus or intercepts an unlock.
final class PausePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(pose: PauseState, screen: NSScreen) {
        let scene = NSHostingView(rootView: PauseScene(pose: pose))
        let size = scene.fittingSize
        let rect = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2,
                          width: size.width, height: size.height)
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        isRestorable = false
        canHide = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        animationBehavior = .none
        level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary,
                              .stationary, .ignoresCycle]
        contentView = scene
    }
}

@MainActor
final class PauseAnimation {
    private var panel: PausePanel?
    private var dismissal: Task<Void, Never>?

    func play(_ transition: LockController.Transition) {
        dismiss()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let panel = PausePanel(pose: transition == .engaged ? .closing : .opening, screen: screen)
        self.panel = panel
        panel.orderFrontRegardless()
        dismissal = Task { [weak self, weak panel] in
            // The app may be hidden by now. Don't wait for a window animation
            // completion to dispose of the panel.
            do { try await Task.sleep(for: .seconds(PauseScene.duration)) } catch { return }
            guard let panel, self?.panel === panel else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissal?.cancel()
        dismissal = nil
        panel?.orderOut(nil)
        panel = nil
    }
}
