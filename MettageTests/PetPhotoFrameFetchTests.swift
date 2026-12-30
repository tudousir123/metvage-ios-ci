import XCTest
@testable import Mettage

final class PetPhotoFrameFetchTests: XCTestCase {
    func testRoleAtAndAroundThreshold() {
        XCTAssertEqual(PetPhotoFrameFetch.imageRole(displayLongestSide: 136), .gridTile)
        XCTAssertEqual(PetPhotoFrameFetch.imageRole(displayLongestSide: 190), .gridTile)
        XCTAssertEqual(PetPhotoFrameFetch.imageRole(displayLongestSide: 240), .gridTile)
        XCTAssertEqual(PetPhotoFrameFetch.imageRole(displayLongestSide: 240.1), .detail)
        XCTAssertEqual(PetPhotoFrameFetch.imageRole(displayLongestSide: 1200), .detail)
    }
}
