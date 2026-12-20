import AppKit
import Carbon.HIToolbox
import Combine

enum TimeLimit: Int, CaseIterable {
    case manual = 0, one = 1, five = 5, fifteen = 15, thirty = 30, sixty = 60

    func label(in language: AppLanguage) -> String {
        self == .manual ? language.text(.manual) : language.text(.minutes, rawValue)
    }
}

enum ShortcutWarning: Equatable {
    case unavailable(Shortcut)
    case invalid, reopen, activationFailed, lockEnded

    func text(in language: AppLanguage) -> String {
        switch self {
        case .unavailable(let shortcut): language.text(.shortcutConflict, shortcut.label(in: language))
        case .invalid: language.text(.invalidShortcut)
        case .reopen: language.text(.reopenMenu)
        case .activationFailed: language.text(.activationFailed)
        case .lockEnded: language.extended(.lockEnded)
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    let systemKeys: SystemKeyAccess
    let loginItem: LoginItem
    private let defaults: UserDefaults
    private var monitor: Any?
    private var warningBeforeSelection: ShortcutWarning?
    @Published private(set) var shortcut: Shortcut
    @Published private(set) var ready = false
    @Published private(set) var choosing = false
    @Published var warning: ShortcutWarning?
    @Published private var systemLanguage: AppLanguage
    @Published var languageOverride: AppLanguage? {
        didSet {
            if let languageOverride {
                defaults.set(languageOverride.rawValue, forKey: "appLanguage")
            } else {
                defaults.removeObject(forKey: "appLanguage")
            }
        }
    }
    var language: AppLanguage { languageOverride ?? systemLanguage }

    @Published var startMinimized: Bool {
        didSet { defaults.set(startMinimized, forKey: "startMinimized") }
    }

    @Published var limit: TimeLimit {
        didSet { defaults.set(limit.rawValue, forKey: "lockMinutes") }
    }
    @Published var sound: Bool {
        didSet { defaults.set(sound, forKey: "playSounds") }
    }

    init(defaults: UserDefaults = .standard, preferredLanguages: [String] = Locale.preferredLanguages,
         systemKeys: SystemKeyAccess? = nil, loginItem: LoginItem = LoginItem()) {
        self.systemKeys = systemKeys ?? SystemKeyAccess(defaults: defaults)
        self.loginItem = loginItem
        self.defaults = defaults
        startMinimized = defaults.object(forKey: "startMinimized") as? Bool ?? false
        defaults.removeObject(forKey: "menuDesign")
        systemLanguage = AppLanguage.preferred(for: preferredLanguages)
        languageOverride = defaults.string(forKey: "appLanguage").flatMap(AppLanguage.init(rawValue:))
        if let data = defaults.data(forKey: "shortcut"),
           let value = try? JSONDecoder().decode(Shortcut.self, from: data), value.valid {
            shortcut = value
        } else {
            shortcut = .standard
        }
        limit = TimeLimit(rawValue: defaults.integer(forKey: "lockMinutes")) ?? .manual
        sound = defaults.object(forKey: "playSounds") as? Bool ?? true
    }

    func refreshLanguage(_ preferredLanguages: [String] = Locale.preferredLanguages) {
        let next = AppLanguage.preferred(for: preferredLanguages)
        if systemLanguage != next { systemLanguage = next }
    }

    func choose(_ candidate: Shortcut, register: (Shortcut) -> Bool) {
        cancelSelection()
        guard candidate.valid, register(candidate) else {
            warning = .unavailable(candidate)
            return
        }
        ready = true
        warning = nil
        if candidate != shortcut {
            shortcut = candidate
            defaults.set(try? JSONEncoder().encode(candidate), forKey: "shortcut")
        }
    }

    func beginSelection(choose: @escaping @MainActor (Shortcut) -> Void) {
        guard !choosing else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                guard let self, self.choosing, NSApp.isActive else { return false }
                if event.isARepeat { return true }
                if event.keyCode == kVK_Escape && event.modifierFlags.isDisjoint(with: [.control, .option, .shift, .command]) {
                    self.cancelSelection()
                } else if let key = Shortcut.selected(by: event) {
                    choose(key)
                } else {
                    self.warning = .invalid
                }
                return true
            }
            return consumed ? nil : event
        }
        guard monitor != nil else {
            warning = warning ?? .reopen
            return
        }
        warningBeforeSelection = warning
        warning = nil
        choosing = true
    }

    func cancelSelection() {
        guard choosing else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        choosing = false
        warning = warningBeforeSelection
        warningBeforeSelection = nil
    }
}
