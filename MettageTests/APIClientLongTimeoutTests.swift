import Foundation
import XCTest
@testable import Mettage

final class APIClientLongTimeoutTests: XCTestCase {
    func testInjectedSessionIsReturnedUnchanged() {
        let injected = URLSession(configuration: .ephemeral)
        defer { injected.invalidateAndCancel() }
        XCTAssertTrue(APIClientLongTimeout.resolve(injected) === injected)
    }

    func testDefaultSessionHasLongTimeoutConfiguration() {
        let session = APIClientLongTimeout.resolve(nil)
        defer { session.invalidateAndCancel() }
        XCTAssertEqual(session.configuration.timeoutIntervalForRequest, 190)
        XCTAssertEqual(session.configuration.timeoutIntervalForResource, 210)
        XCTAssertTrue(session.configuration.waitsForConnectivity)
    }
}
