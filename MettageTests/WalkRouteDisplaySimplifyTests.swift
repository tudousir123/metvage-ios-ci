import XCTest
@testable import Mettage

final class WalkRouteDisplaySimplifyTests: XCTestCase {
    func testPrivacyTrimUsesInclusiveDistanceBounds() {
        XCTAssertEqual(WalkRouteDisplaySimplify.privacyTrimRange(
            cumulative: [0, 100, 300, 450, 700, 900, 1000]
        ), 2..<5)
        XCTAssertNil(WalkRouteDisplaySimplify.privacyTrimRange(cumulative: []))
        XCTAssertNil(WalkRouteDisplaySimplify.privacyTrimRange(cumulative: [0]))
        XCTAssertNil(WalkRouteDisplaySimplify.privacyTrimRange(
            cumulative: [0, 300, 600]
        ))
        XCTAssertNil(WalkRouteDisplaySimplify.privacyTrimRange(
            cumulative: [0, 1000]
        ))
        XCTAssertEqual(WalkRouteDisplaySimplify.privacyTrimRange(
            cumulative: [0, 350, 700]
        ), 1..<2)
    }

    func testPrivacyTrimMatchesLinearInclusiveScan() {
        let cumulative: [Double] = [0, 50, 120, 280, 300, 410, 699, 700, 701, 900, 1200]
        let range = WalkRouteDisplaySimplify.privacyTrimRange(
            cumulative: cumulative, trimMeters: 300
        )
        XCTAssertEqual(range, 4..<10)

        var linear: [Int] = []
        let total = cumulative.last!
        for idx in 0..<cumulative.count {
            let dist = cumulative[idx]
            if dist >= 300 && dist <= total - 300 {
                linear.append(idx)
            }
        }
        XCTAssertEqual(Array(range!), linear)
    }

    func testSimplificationKeepsOrderEndpointsAndCap() {
        let points = Array(0..<1001)
        let result = WalkRouteDisplaySimplify.simplified(points)
        XCTAssertEqual(result.count, 500)
        XCTAssertEqual(result.first, 0)
        XCTAssertEqual(result.last, 1000)
        XCTAssertEqual(result, result.sorted())
        XCTAssertEqual(WalkRouteDisplaySimplify.simplified([0, 1, 2]), [0, 1, 2])
        XCTAssertEqual(WalkRouteDisplaySimplify.simplified(points, maxVertices: 1),
                       [0, 1000])
        XCTAssertEqual(WalkRouteDisplaySimplify.simplified([7], maxVertices: 0), [7])
    }
}
