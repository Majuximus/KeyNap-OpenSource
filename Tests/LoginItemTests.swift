import XCTest
@testable import InputPause

final class LoginItemTests: XCTestCase {
    @MainActor private final class Service {
        var status: LoginItem.Status = .notRegistered
        var changes: [Bool] = []
        var settingsOpened = 0
        var onChange: ((Bool) throws -> Void)?

        func makeItem() -> LoginItem {
            LoginItem(readStatus: { self.status }, setRegistration: { enabled in
                self.changes.append(enabled)
                if let change = self.onChange {
                    try change(enabled)
                } else {
                    self.status = enabled ? .enabled : .notRegistered
                }
            }, openSettings: { self.settingsOpened += 1 })
        }
    }

    @MainActor func testRegistrationIsOptInAndIndependentOfMinimizedLaunch() throws {
        let suite = "InputPauseLogin-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = Service()
        let item = service.makeItem()
        let preferences = Preferences(defaults: defaults, loginItem: item)
        preferences.startMinimized = true
        item.refresh()
        XCTAssertFalse(item.isEnabled)
        XCTAssertNil(item.notice)
        XCTAssertTrue(service.changes.isEmpty)

        item.setEnabled(true)
        item.setEnabled(true)
        XCTAssertTrue(item.isEnabled)
        XCTAssertTrue(preferences.startMinimized)
        XCTAssertNil(item.notice)
        let relaunched = Preferences(defaults: defaults, loginItem: service.makeItem())
        XCTAssertTrue(relaunched.loginItem.isEnabled)
        XCTAssertTrue(relaunched.startMinimized)
        relaunched.startMinimized = false
        XCTAssertTrue(relaunched.loginItem.isEnabled)
        relaunched.loginItem.setEnabled(false)
        relaunched.loginItem.setEnabled(false)
        XCTAssertFalse(relaunched.loginItem.isEnabled)
        XCTAssertNil(relaunched.loginItem.notice)
        XCTAssertEqual(service.changes, [true, false])
        XCTAssertEqual(service.settingsOpened, 0)
    }

    @MainActor func testPendingApprovalAndExternalChangesNeverReregister() {
        let service = Service()
        let item = service.makeItem()
        service.onChange = { [unowned service] _ in service.status = .requiresApproval }
        item.setEnabled(true)
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.notice, .loginApproval)
        XCTAssertEqual(service.settingsOpened, 0)
        item.setEnabled(true)
        XCTAssertEqual(service.settingsOpened, 1)

        service.status = .enabled
        item.refresh()
        XCTAssertTrue(item.isEnabled)
        XCTAssertNil(item.notice)
        service.status = .requiresApproval
        item.refresh()
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.notice, .loginApproval)
        service.status = .notRegistered
        item.refresh()
        XCTAssertFalse(item.isEnabled)
        XCTAssertNil(item.notice)
        XCTAssertEqual(service.changes, [true])
    }

    @MainActor func testErrorsAndUnconfirmedChangesKeepActualState() {
        let service = Service()
        let item = service.makeItem()
        service.onChange = { _ in throw CocoaError(.fileWriteNoPermission) }
        item.setEnabled(true)
        item.refresh()
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.notice, .loginEnableFailed)
        service.status = .enabled
        item.refresh()
        XCTAssertNil(item.notice)
        item.setEnabled(false)
        XCTAssertTrue(item.isEnabled)
        XCTAssertEqual(item.notice, .loginDisableFailed)
        service.onChange = { _ in }
        item.setEnabled(false)
        XCTAssertTrue(item.isEnabled)
        XCTAssertEqual(item.notice, .loginDisableFailed)
        service.onChange = { [unowned service] _ in
            service.status = .notRegistered
            throw CocoaError(.fileNoSuchFile)
        }
        item.setEnabled(false)
        XCTAssertFalse(item.isEnabled)
        XCTAssertNil(item.notice)
    }

    @MainActor func testMissingMainAppItemAllowsFirstRegistration() {
        let service = Service()
        service.status = .notFound
        let item = service.makeItem()
        XCTAssertFalse(item.isEnabled)
        XCTAssertNil(item.notice)
        XCTAssertTrue(service.changes.isEmpty)
        item.setEnabled(true)
        XCTAssertEqual(service.changes, [true])
        XCTAssertTrue(item.isEnabled)
        XCTAssertNil(item.notice)
        XCTAssertEqual(service.settingsOpened, 0)
        service.onChange = { [unowned service] _ in service.status = .notFound }
        item.setEnabled(false)
        XCTAssertFalse(item.isEnabled)
        XCTAssertNil(item.notice)
    }

    @MainActor func testMissingItemAfterRegistrationShowsHelpAndAllowsRetry() {
        let service = Service()
        service.status = .notFound
        service.onChange = { _ in throw CocoaError(.fileNoSuchFile) }
        let item = service.makeItem()
        item.setEnabled(true)
        item.refresh()
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.notice, .loginUnavailable)
        XCTAssertEqual(service.settingsOpened, 0)
        item.openSettings()
        XCTAssertEqual(service.settingsOpened, 1)
        service.onChange = nil
        item.setEnabled(true)
        XCTAssertTrue(item.isEnabled)
        XCTAssertNil(item.notice)
        XCTAssertEqual(service.changes, [true, true])
    }
}
