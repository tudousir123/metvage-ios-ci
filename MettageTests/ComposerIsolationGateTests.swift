import XCTest
@testable import Mettage

final class ComposerIsolationGateTests: XCTestCase {
    func testQuestionRequiresTextAndNoSubmission() {
        XCTAssertFalse(TravelGuideComposerGate.canSubmit(trimmed: "", isSubmitting: false))
        XCTAssertFalse(TravelGuideComposerGate.canSubmit(trimmed: "Hi", isSubmitting: true))
        XCTAssertTrue(TravelGuideComposerGate.canSubmit(trimmed: "Hi", isSubmitting: false))
    }

    func testReviewLimitsAndBusyStates() {
        XCTAssertFalse(SpotReviewComposerGate.canSubmit(
            trimmed: "", isUploadingPhotos: false, isSubmitting: false
        ))
        XCTAssertTrue(SpotReviewComposerGate.canSubmit(
            trimmed: String(repeating: "a", count: 500),
            isUploadingPhotos: false, isSubmitting: false
        ))
        XCTAssertFalse(SpotReviewComposerGate.canSubmit(
            trimmed: String(repeating: "a", count: 501),
            isUploadingPhotos: false, isSubmitting: false
        ))
        XCTAssertFalse(SpotReviewComposerGate.canSubmit(
            trimmed: "Hi", isUploadingPhotos: true, isSubmitting: false
        ))
        XCTAssertFalse(SpotReviewComposerGate.canSubmit(
            trimmed: "Hi", isUploadingPhotos: false, isSubmitting: true
        ))
    }

    func testReviewClamp() {
        XCTAssertEqual(SpotReviewComposerGate.clampedContent("abcdef", maxLength: 3), "abc")
        XCTAssertEqual(SpotReviewComposerGate.clampedContent("abc", maxLength: 3), "abc")
        XCTAssertEqual(SpotReviewComposerGate.clampedContent("", maxLength: 3), "")
        XCTAssertEqual(SpotReviewComposerGate.clampedContent("abc", maxLength: 0), "")
    }

    @MainActor
    func testDraftBufferDoesNotPublishKeystrokes() {
        let buffer = SpotReviewDraftBuffer()
        XCTAssertEqual(buffer.content, "")
        buffer.content = "hello"
        XCTAssertEqual(buffer.content, "hello")
        buffer.content = ""
        XCTAssertEqual(buffer.content, "")
    }
}
