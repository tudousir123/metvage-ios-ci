import XCTest
@testable import Mettage

final class TravelGuideMiniMapSnapshotTests: XCTestCase {
    private func key(
        lat: Double = 31.123451,
        lng: Double = 121.123451,
        spanLat: Double = 0.01234,
        spanLng: Double = 0.02345,
        count: Int = 20,
        width: Int = 900,
        height: Int = 450
    ) -> String {
        TravelGuideMiniMapSnapshot.cacheKey(
            centerLat: lat,
            centerLng: lng,
            spanLat: spanLat,
            spanLng: spanLng,
            pointCount: count,
            pixelWidth: width,
            pixelHeight: height
        )
    }

    func testRoundedJitterSharesKey() {
        XCTAssertEqual(key(), key())
        XCTAssertEqual(key(), key(lat: 31.123452, lng: 121.123452))
    }

    func testCountSizeAndSpanChangeKey() {
        XCTAssertNotEqual(key(), key(count: 21))
        XCTAssertNotEqual(key(), key(width: 901))
        XCTAssertNotEqual(key(), key(height: 451))
        XCTAssertNotEqual(key(), key(spanLat: 0.01235))
        XCTAssertNotEqual(key(), key(spanLng: 0.02346))
    }
}
