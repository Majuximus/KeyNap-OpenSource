import AppKit

@MainActor
final class Chimes {
    enum Cue: String, CaseIterable {
        case lock = "Lock", unlock = "Unlock"

        func load() -> NSSound? {
            guard let url = Bundle.main.url(forResource: rawValue, withExtension: "wav") else { return nil }
            return NSSound(contentsOf: url, byReference: false)
        }
    }

    private let lock = Cue.lock.load()
    private let unlock = Cue.unlock.load()

    func play(_ cue: Cue) {
        lock?.stop()
        unlock?.stop()
        let sound = cue == .lock ? lock : unlock
        sound?.currentTime = 0
        sound?.play()
    }
}
