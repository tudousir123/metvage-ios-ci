import Foundation

struct ComposerPublishGate {
    private(set) var isInFlight = false

    mutating func tryBegin() -> Bool {
        guard !isInFlight else { return false }
        isInFlight = true
        return true
    }

    mutating func finish() {
        isInFlight = false
    }
}
