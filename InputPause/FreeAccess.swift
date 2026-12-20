import Foundation
import Combine

/// All lock sessions are free.
@MainActor
final class AccessStore: ObservableObject {
    let canLock = true
    let busy = false
    init(defaults: UserDefaults = .standard) {}
    func start() {}
    func didLock() {}
}
