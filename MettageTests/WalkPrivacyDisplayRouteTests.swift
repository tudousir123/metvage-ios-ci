import XCTest
@testable import Mettage

final class WalkPrivacyDisplayRouteTests: XCTestCase {
    func testEmptyOrShortTrimNeverFallsBackWhenPrivateTrimRequired() {
        let original = [1, 2, 3]
        XCTAssertTrue(WalkPrivacyDisplayRoute.source(
            trimmed: [Int](), original: original, privacyRequired: true
        ).isEmpty)
        XCTAssertTrue(WalkPrivacyDisplayRoute.source(
            trimmed: [Int](), original: [Int](), privacyRequired: true
        ).isEmpty)
    }

    func testNonemptyTrimIsTheOnlyPublicTrimSource() {
        XCTAssertEqual(WalkPrivacyDisplayRoute.source(
            trimmed: [2, 3], original: [1, 2, 3, 4], privacyRequired: true
        ), [2, 3])
    }

    func testPrivacyOffUsesOriginalIncludingEmptyOriginal() {
        XCTAssertEqual(WalkPrivacyDisplayRoute.source(
            trimmed: [2], original: [1, 2, 3], privacyRequired: false
        ), [1, 2, 3])
        XCTAssertTrue(WalkPrivacyDisplayRoute.source(
            trimmed: [1], original: [Int](), privacyRequired: false
        ).isEmpty)
    }
}
