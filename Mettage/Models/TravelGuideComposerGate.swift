import Foundation

enum TravelGuideComposerGate {
    static func canSubmit(trimmed: String, isSubmitting: Bool) -> Bool {
        !trimmed.isEmpty && !isSubmitting
    }
}
