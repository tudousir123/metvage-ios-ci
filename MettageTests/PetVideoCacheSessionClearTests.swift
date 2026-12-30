import XCTest
@testable import Mettage

final class PetVideoCacheSessionClearTests: XCTestCase {
    func testEndedSessionAlwaysClears() {
        XCTAssertTrue(PetVideoCacheSessionClear.shouldClear(
            previousUserId: nil, incomingUserId: nil, sessionEnded: true
        ))
        XCTAssertTrue(PetVideoCacheSessionClear.shouldClear(
            previousUserId: "a", incomingUserId: "a", sessionEnded: true
        ))
    }

    func testOnlySwitchBetweenNonemptyDifferentUsersClears() {
        XCTAssertTrue(PetVideoCacheSessionClear.shouldClear(
            previousUserId: "a", incomingUserId: "b", sessionEnded: false
        ))
        for (previous, incoming) in [
            ("a", "a"), (nil, "a"), ("", "a"),
            ("a", ""), ("a", nil), (nil, nil)
        ] as [(String?, String?)] {
            XCTAssertFalse(PetVideoCacheSessionClear.shouldClear(
                previousUserId: previous,
                incomingUserId: incoming,
                sessionEnded: false
            ))
        }
    }

    func testTrimmedIdsMatchExistingPolicyNormalize() {
        XCTAssertFalse(PetVideoCacheSessionClear.shouldClear(
            previousUserId: " a ", incomingUserId: "a", sessionEnded: false
        ))
        XCTAssertTrue(PetVideoCacheSessionClear.shouldClear(
            previousUserId: " a ", incomingUserId: " b ", sessionEnded: false
        ))
        XCTAssertFalse(PetVideoCacheSessionClear.shouldClear(
            previousUserId: "   ", incomingUserId: "a", sessionEnded: false
        ))
    }
}
