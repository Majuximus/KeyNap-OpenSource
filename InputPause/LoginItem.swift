import Observation
import ServiceManagement

@MainActor
@Observable
final class LoginItem {
    typealias Status = SMAppService.Status

    private let readStatus: () -> Status
    private let setRegistration: (Bool) throws -> Void
    let openSettings: () -> Void
    private var status: Status
    private var changeFailed = false

    init(readStatus: @escaping () -> Status = { SMAppService.mainApp.status },
         setRegistration: @escaping (Bool) throws -> Void = { enabled in
             if enabled {
                 try SMAppService.mainApp.register()
             } else {
                 try SMAppService.mainApp.unregister()
             }
         },
         openSettings: @escaping () -> Void = { SMAppService.openSystemSettingsLoginItems() }) {
        self.readStatus = readStatus
        self.setRegistration = setRegistration
        self.openSettings = openSettings
        status = readStatus()
    }

    var isEnabled: Bool { status == .enabled }

    var notice: AppText? {
        switch status {
        case .enabled: changeFailed ? .loginDisableFailed : nil
        case .notRegistered: changeFailed ? .loginEnableFailed : nil
        case .requiresApproval: .loginApproval
        case .notFound: changeFailed ? .loginUnavailable : nil
        @unknown default: .loginUnavailable
        }
    }

    func refresh() {
        let current = readStatus()
        guard current != status else { return }
        status = current
        changeFailed = false
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        guard enabled != isEnabled else { return }
        // macOS can return .notFound before the main app has a login item.
        // Let the first explicit switch-on attempt create it.
        guard status == .notRegistered || status == .notFound || status == .enabled else {
            openSettings()
            return
        }

        // A request can throw after an external change or succeed pending approval.
        // The resulting macOS status decides both the switch and its feedback.
        try? setRegistration(enabled)
        refresh()
        changeFailed = isEnabled != enabled
    }
}
