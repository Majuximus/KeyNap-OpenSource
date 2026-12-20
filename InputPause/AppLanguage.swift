import Foundation

enum AppLanguage: String, CaseIterable {
    case english = "en"
    case german = "de"

    var name: String { self == .english ? "English" : "Deutsch" }

    static func preferred(for languages: [String]) -> AppLanguage {
        // Honor macOS preference order, including regional variants such as de-AT.
        let matches = Bundle.preferredLocalizations(from: allCases.map(\.rawValue),
                                                    forPreferences: languages + [english.rawValue])
        return matches.first.flatMap(AppLanguage.init(rawValue:)) ?? .english
    }

    static let bundles: [AppLanguage: Bundle] = Dictionary(
        uniqueKeysWithValues: allCases.compactMap { language in
            guard let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"),
                  let bundle = Bundle(url: url) else { return nil }
            return (language, bundle)
        }
    )

    func text(_ key: AppText, _ arguments: CVarArg...) -> String {
        let bundle = Self.bundles[self] ?? Self.bundles[.english] ?? .main
        let format = bundle.localizedString(forKey: key.rawValue, value: nil, table: nil)
        return arguments.isEmpty ? format : String(format: format, arguments: arguments)
    }
}

enum AppText: String, CaseIterable {
    case tagline, info, back, quit, shortcut
    case settings, startMinimized, startMinimizedHelp, startWithWindowHelp
    case startAtLogin, startAtLoginHelp, loginApproval, loginUnavailable
    case loginEnableFailed, loginDisableFailed, openLoginItems
    case changeShortcut, cancel, shortcutHelp, unlockAfter, timerHelp
    case manual, minutes, sounds, soundHelp, language, automatic
    case recordShortcut, useDefault, lockNow, retryShortcut
    case lockHelpTitle, lockHelp, costTitle
    case limitsTitle, limits, privacy
    case locked, locking, unlockWith, space
    case invalidShortcut, shortcutConflict, reopenMenu, activationFailed
}
