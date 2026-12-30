import Foundation

enum SpotReviewComposerGate {
    static func canSubmit(
        trimmed: String,
        isUploadingPhotos: Bool,
        isSubmitting: Bool,
        maxLength: Int = 500
    ) -> Bool {
        !trimmed.isEmpty && trimmed.count <= maxLength
            && !isUploadingPhotos && !isSubmitting
    }

    static func clampedContent(_ content: String, maxLength: Int = 500) -> String {
        String(content.prefix(max(0, maxLength)))
    }
}

@MainActor
final class SpotReviewDraftBuffer {
    var content = ""
}
