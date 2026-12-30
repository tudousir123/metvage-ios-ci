import Foundation
import XCTest
@testable import Mettage

final class MapLocationFixReuseTests: XCTestCase {
    func testFreshFixAndThirtySecondBoundary() {
        XCTAssertEqual(MapLocationFixReuse.maxAge, 30)
        let timestamp = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(MapLocationFixReuse.shouldReuse(
            existingTimestamp: nil, now: timestamp
        ))
        XCTAssertTrue(MapLocationFixReuse.shouldReuse(
            existingTimestamp: timestamp,
            now: Date(timeIntervalSince1970: 1029.999)
        ))
        XCTAssertFalse(MapLocationFixReuse.shouldReuse(
            existingTimestamp: timestamp,
            now: Date(timeIntervalSince1970: 1030)
        ))
        XCTAssertFalse(MapLocationFixReuse.shouldReuse(
            existingTimestamp: timestamp,
            now: Date(timeIntervalSince1970: 1031)
        ))
    }
}
