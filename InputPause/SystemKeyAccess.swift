import AppKit
import ApplicationServices
import Observation

@MainActor
@Observable
final class SystemKeyAccess {
    enum Issue {
        case missingPermission, filterFailed
    }

    private let defaults: UserDefaults
    private let filter: any MediaFiltering
    private let preflight: () -> Bool
    private let prompt: () -> Void
    private let openSettings: () -> Void
    private(set) var permissionGranted = false
    private(set) var filterFailed = false

    // The saved selection describes intent. Only a running filter can confirm a lock.
    var issue: Issue? {
        guard !groups.isEmpty else { return nil }
        guard permissionGranted else { return .missingPermission }
        return filterFailed ? .filterFailed : nil
    }

    var groups: MediaKeys {
        didSet {
            defaults.set(groups.rawValue, forKey: "mediaKeys")
            if groups.isEmpty { filterFailed = false }
        }
    }

    private static func systemWideAccessibility() -> Bool {
        #if compiler(>=6.4.4)
        if #available(macOS 27.3, *) {
            // Permission for a single target app cannot cover a session-wide tap.
            return AXIsProcessTrustedWithOptions([
                kAXTrustedCheckOptionTargetBundleIdentifier as String: kAXTrustedCheckTargetAllApplications
            ] as CFDictionary)
        }
        #endif
        return AXIsProcessTrusted()
    }

    // The event-posting preflight alone can miss a live Accessibility grant.
    // Only beginFiltering confirms that the selected filter actually runs.
    static func hasFilterAccess(accessibility: @MainActor () -> Bool = systemWideAccessibility,
                                postEvents: () -> Bool = CGPreflightPostEventAccess) -> Bool {
        accessibility() || postEvents()
    }

    init(defaults: UserDefaults = .standard, filter: any MediaFiltering = MediaKeyTap(),
         preflight: @escaping () -> Bool = { SystemKeyAccess.hasFilterAccess() },
         prompt: @escaping () -> Void = { _ = CGRequestPostEventAccess() },
         openSettings: @escaping () -> Void = {
             let privacy = "x-apple.systempreferences:com.apple.preference.security"
             if let url = URL(string: privacy + "?Privacy_Accessibility"), NSWorkspace.shared.open(url) { return }
             if let url = URL(string: privacy) { NSWorkspace.shared.open(url) }
         }) {
        self.defaults = defaults
        self.filter = filter
        self.preflight = preflight
        self.prompt = prompt
        self.openSettings = openSettings
        if let value = defaults.object(forKey: "mediaKeys") as? Int,
           (0...MediaKeys.all.rawValue).contains(value) {
            groups = MediaKeys(rawValue: value)
        } else {
            groups = .all
        }
    }

    func refreshPermission() {
        let granted = preflight()
        if permissionGranted != granted {
            permissionGranted = granted
            filterFailed = false
        }
    }

    func setGroup(_ group: MediaKeys, enabled: Bool) {
        if enabled {
            groups.insert(group)
            requestPermission()
        } else {
            groups.remove(group)
        }
    }

    func requestPermissionOnFirstLaunch() {
        let key = "didCheckExtendedLockOnLaunch"
        guard !defaults.bool(forKey: key) else { return }
        // Record the check before macOS can interrupt or restart the app.
        // Permission itself is always read from macOS.
        defaults.set(true, forKey: key)
        requestPermission()
    }

    // Keep polling, menu navigation and lock sessions free of system dialogs.
    func requestPermission(openSettingsIfNeeded: Bool = false) {
        refreshPermission()
        guard issue == .missingPermission else { return }
        prompt()
        refreshPermission()
        if openSettingsIfNeeded && !permissionGranted { openSettings() }
    }

    private var filtering = false

    // The local shield is already engaged. Only report an extended lock when
    // the tap is running. Lack of access must never prevent a standard lock.
    func beginFiltering(shortcut: Shortcut, unlock: @escaping @MainActor () -> Void) -> Bool {
        filterFailed = false
        guard !groups.isEmpty else { return false }
        refreshPermission()
        guard permissionGranted else { return false }
        guard filter.start(groups, shortcut: shortcut, unlock: unlock), filter.isActive else {
            filter.stop()
            filterFailed = true
            return false
        }
        filtering = true
        return true
    }

    func filterIntact() -> Bool {
        guard filtering else { return true }
        refreshPermission()
        guard filter.isActive, permissionGranted else {
            filterFailed = true
            return false
        }
        return true
    }

    func endFiltering() {
        if filtering { filter.stop() }
        filtering = false
    }
}
