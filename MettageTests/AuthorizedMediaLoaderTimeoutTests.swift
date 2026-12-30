import Foundation
import XCTest
@testable import Mettage

final class AuthorizedMediaLoaderTimeoutTests: XCTestCase {
    func testConstantsAndCopiedConfiguration() {
        XCTAssertEqual(AuthorizedMediaLoaderTimeout.request, 20)
        XCTAssertEqual(AuthorizedMediaLoaderTimeout.resource, 45)

        let original = URLSessionConfiguration.ephemeral
        original.timeoutIntervalForRequest = 60
        original.timeoutIntervalForResource = 120
        original.httpAdditionalHeaders = ["X-Test": "retained"]

        let configured = AuthorizedMediaLoaderTimeout.apply(to: original)
        XCTAssertFalse(configured === original)
        XCTAssertEqual(configured.timeoutIntervalForRequest, 20)
        XCTAssertEqual(configured.timeoutIntervalForResource, 45)
        XCTAssertEqual(original.timeoutIntervalForRequest, 60)
        XCTAssertEqual(original.timeoutIntervalForResource, 120)
        XCTAssertEqual(
            configured.httpAdditionalHeaders?["X-Test"] as? String,
            "retained"
        )
        XCTAssertEqual(
            configured.waitsForConnectivity,
            original.waitsForConnectivity
        )
    }
}
