import AppKit

@MainActor
final class LockController {
    enum Transition { case engaged, released }
    enum End {
        case unlocked, interrupted, activationFailed, mediaUnavailable
    }

    private let shield: any LockSurface
    private let play: @MainActor (Chimes.Cue) -> Void
    private let preferences: Preferences
    private let access: AccessStore
    private var status: ShieldStatus?
    private var ticker: Task<Void, Never>?
    private var updatingSurface = false
    private var pendingEnd: End?
    var onTransition: ((Transition) -> Void)?
    var onFinish: ((End) -> Void)?

    var isPresenting: Bool { status != nil }

    init(preferences: Preferences, access: AccessStore, shield: any LockSurface = Shield(),
         play: @escaping @MainActor (Chimes.Cue) -> Void = Chimes().play) {
        self.shield = shield
        self.play = play
        self.preferences = preferences
        self.access = access
    }

    func start() {
        guard !isPresenting, !updatingSurface, preferences.ready, access.canLock else { return }
        let status = ShieldStatus(shortcut: preferences.shortcut, language: preferences.language)
        self.status = status
        updateSurface { shield.show(status) }
        guard self.status === status else { return }

        // Activation is asynchronous and may be denied by the current app.
        ticker = Task { [weak self] in
            guard let self, self.status === status else { return }
            let deadline = ContinuousClock.now + .seconds(1)
            while !shield.hasFocus && .now < deadline {
                do { try await Task.sleep(for: .milliseconds(25)) } catch { return }
            }
            guard !Task.isCancelled, self.status === status else { return }
            guard access.canLock, shield.hasFocus, shield.screensMatch else {
                stop(.activationFailed)
                return
            }
            let unlock: @MainActor () -> Void = { [weak self, status] in
                guard let self, self.status === status else { return }
                self.stop()
            }
            let engaged = updateSurface { self.shield.engage(unlock: unlock) }
            guard self.status === status else { return }
            guard engaged, shield.hasFocus, shield.screensMatch else {
                stop(.activationFailed)
                return
            }
            let extended = updateSurface {
                preferences.systemKeys.beginFiltering(shortcut: status.shortcut, unlock: unlock)
            }
            guard self.status === status else { return }
            guard shield.hasFocus, shield.screensMatch else {
                stop(.activationFailed)
                return
            }
            // Freeze the result for this session, even if access changes later.
            status.mode = extended ? .extended : (preferences.systemKeys.groups.isEmpty ? .standard : .limited)
            let session = LockSession(limit: preferences.limit, now: .now)
            status.active = true
            guard self.status === status else { return }
            access.didLock()
            if preferences.sound { play(.lock) }
            if self.status === status { onTransition?(.engaged) }
            while !Task.isCancelled, self.status === status {
                guard shield.hasFocus, shield.screensMatch else {
                    stop(.interrupted)
                    return
                }
                guard preferences.systemKeys.filterIntact() else {
                    stop(.mediaUnavailable)
                    return
                }
                let seconds = session.remaining(at: .now)
                guard seconds != 0 else {
                    stop()
                    return
                }
                if status.seconds != seconds { status.seconds = seconds }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
        }
    }

    func screenParametersChanged() {
        if isPresenting && !shield.screensMatch { stop(.interrupted) }
    }

    // AppKit can synchronously send a focus or screen notification during a
    // window change. Finish that change before undoing all of its effects.
    private func updateSurface<T>(_ update: () -> T) -> T {
        updatingSurface = true
        let result = update()
        updatingSurface = false
        if let reason = pendingEnd {
            pendingEnd = nil
            stop(reason)
        }
        return result
    }

    func stop(_ reason: End = .unlocked) {
        guard let status else { return }
        if updatingSurface {
            if pendingEnd == nil { pendingEnd = reason }
            return
        }
        self.status = nil
        ticker?.cancel()
        ticker = nil
        updateSurface {
            preferences.systemKeys.endFiltering()
            shield.dismiss()
        }
        if status.active && preferences.sound { play(.unlock) }
        // The finish handler returns focus to the previous app. Show the
        // nonactivating wake panel while Input Pause is still visible.
        if status.active, reason == .unlocked, !isPresenting { onTransition?(.released) }
        onFinish?(reason)
    }
}
