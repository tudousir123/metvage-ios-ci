import Foundation

enum PetVideoSlotKeep {
    static func shouldRetainActionSlots(
        playbackEligible: Bool,
        memoryPressure: Bool
    ) -> Bool {
        playbackEligible && !memoryPressure
    }
}
