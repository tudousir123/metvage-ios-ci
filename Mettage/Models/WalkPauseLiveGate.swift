import Foundation

enum WalkPauseLiveGate {
    static func shouldKeepLiveUpdates(
        isRecording: Bool,
        isPaused: Bool
    ) -> Bool {
        isRecording && !isPaused
    }
}
