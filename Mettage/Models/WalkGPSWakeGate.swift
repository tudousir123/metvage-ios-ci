import Foundation

enum WalkGPSWakeGate {
    static func shouldRequestOneShotLocation(
        isRecording: Bool,
        isPaused: Bool
    ) -> Bool {
        isRecording && !isPaused
    }
}
