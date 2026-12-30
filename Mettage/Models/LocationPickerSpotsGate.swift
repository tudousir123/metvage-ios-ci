import Foundation

struct LocationPickerSpotsGate {
    private var generation: UInt64 = 0
    private var hasActiveLoad = false

    mutating func beginLoad() -> UInt64 {
        generation &+= 1
        hasActiveLoad = true
        return generation
    }

    mutating func cancel() {
        generation &+= 1
        hasActiveLoad = false
    }

    func isCurrent(_ token: UInt64) -> Bool {
        hasActiveLoad && token == generation
    }
}
