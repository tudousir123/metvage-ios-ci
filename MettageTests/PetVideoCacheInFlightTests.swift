import XCTest
@testable import Mettage

final class PetVideoCacheInFlightTests: XCTestCase {
    func testJoiningAndLeavingWaiters() {
        let one = PetVideoCacheInFlight.remaining(afterJoining: 0)
        let two = PetVideoCacheInFlight.remaining(afterJoining: one)
        XCTAssertEqual(two, 2)
        let remaining = PetVideoCacheInFlight.remaining(afterLeaving: two)
        XCTAssertEqual(remaining, 1)
        XCTAssertFalse(PetVideoCacheInFlight.shouldCancel(remaining: remaining))
        XCTAssertTrue(PetVideoCacheInFlight.shouldCancel(
            remaining: PetVideoCacheInFlight.remaining(afterLeaving: remaining)
        ))
    }

    func testCountsNeverBecomeNegative() {
        XCTAssertEqual(PetVideoCacheInFlight.remaining(afterLeaving: 0), 0)
        XCTAssertEqual(PetVideoCacheInFlight.remaining(afterLeaving: -1), 0)
        XCTAssertEqual(PetVideoCacheInFlight.remaining(afterJoining: -1), 1)
        XCTAssertEqual(PetVideoCacheInFlight.remaining(afterJoining: .max), .max)
    }
}
