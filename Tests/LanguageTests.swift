import Carbon.HIToolbox
import XCTest
@testable import InputPause

final class LanguageTests: XCTestCase {
    func testAutomaticLanguageFollowsMacPreferenceOrder() {
        for tag in ["de-AT", "de-DE", "de-CH", "de", "de-LI"] {
            XCTAssertEqual(AppLanguage.preferred(for: [tag, "en-US"]), .german)
        }
        XCTAssertEqual(AppLanguage.preferred(for: ["fr-CA", "de-AT", "en"]), .german)
        XCTAssertEqual(AppLanguage.preferred(for: ["en-GB", "de-DE"]), .english)
        XCTAssertEqual(AppLanguage.preferred(for: ["fr-DE", "it-IT"]), .english)
        XCTAssertEqual(AppLanguage.preferred(for: []), .english)
    }

    @MainActor func testAutomaticFollowsChangesWithoutPersistingSystemLanguage() throws {
        let suite = "InputPauseLanguages-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = Preferences(defaults: defaults, preferredLanguages: ["de-AT"])
        XCTAssertNil(settings.languageOverride)
        XCTAssertEqual(settings.language, .german)
        settings.refreshLanguage(["en-US"])
        XCTAssertEqual(settings.language, .english)
        XCTAssertNil(defaults.string(forKey: "appLanguage"))
        defaults.set("unknown", forKey: "appLanguage")
        XCTAssertEqual(Preferences(defaults: defaults, preferredLanguages: ["de-CH"]).language, .german)
    }

    @MainActor func testExistingChoicePersistsUntilAutomaticIsSelected() throws {
        let suite = "InputPauseLanguages-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(3, forKey: "remaining")
        defaults.set(5, forKey: "lockMinutes")
        defaults.set("en", forKey: "appLanguage")
        let settings = Preferences(defaults: defaults, preferredLanguages: ["de-AT"])
        XCTAssertEqual(settings.language, .english)
        settings.languageOverride = .german
        let restored = Preferences(defaults: defaults, preferredLanguages: ["en-US"])
        XCTAssertEqual(restored.language, .german)
        XCTAssertEqual(restored.limit.label(in: restored.language), "5 Min.")
        restored.refreshLanguage(["fr-FR"])
        XCTAssertEqual(restored.language, .german)
        restored.languageOverride = nil
        XCTAssertEqual(restored.language, .english)
        XCTAssertNil(defaults.string(forKey: "appLanguage"))
        let relaunched = Preferences(defaults: defaults, preferredLanguages: ["de-AT"])
        XCTAssertEqual(relaunched.language, .german)
        XCTAssertEqual(relaunched.limit, .five)
        XCTAssertEqual(defaults.integer(forKey: "remaining"), 3)
    }

    func testBothLanguageTablesAreCompleteAndAcceptTheSameArguments() throws {
        XCTAssertEqual(Bundle.main.developmentLocalization, "en")
        let expected = Set(AppText.allCases.map(\.rawValue))
        for language in AppLanguage.allCases {
            let folder = try XCTUnwrap(Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"))
            let data = try Data(contentsOf: folder.appendingPathComponent("Localizable.strings"))
            let table = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
            XCTAssertEqual(Set(table.keys), expected)
            for key in AppText.allCases {
                let value = language.text(key)
                XCTAssertEqual(table[key.rawValue], value)
                XCTAssertFalse(value.isEmpty)
                let argument: String
                switch key {
                case .minutes: argument = "%ld"
                case .shortcutHelp, .lockHelp, .unlockWith, .shortcutConflict: argument = "%@"
                case .loginApproval, .loginUnavailable, .loginEnableFailed, .loginDisableFailed: argument = "%@"
                default: argument = ""
                }
                XCTAssertEqual(value.filter { $0 == "%" }.count, argument.isEmpty ? 0 : 1, key.rawValue)
                if !argument.isEmpty { XCTAssertTrue(value.contains(argument), key.rawValue) }
            }
        }
        XCTAssertEqual(AppLanguage.english.text(.locked), "Locked")
        XCTAssertEqual(AppLanguage.german.text(.locked), "Gesperrt")
    }

    func testExistingSpaceShortcutAndWarningFollowLanguage() {
        let shortcut = Shortcut(code: UInt16(kVK_Space), modifiers: NSEvent.ModifierFlags.control.rawValue, key: "Leertaste")
        let warning = ShortcutWarning.unavailable(shortcut)
        XCTAssertTrue(shortcut.valid)
        XCTAssertEqual(shortcut.label(in: .english), "⌃Space")
        XCTAssertEqual(shortcut.spoken(in: .english), "Control + Space")
        XCTAssertEqual(shortcut.label(in: .german), "⌃Leertaste")
        XCTAssertTrue(warning.text(in: .english).contains("⌃Space"))
        XCTAssertTrue(warning.text(in: .german).contains("⌃Leertaste"))
    }
}
