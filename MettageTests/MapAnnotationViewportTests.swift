import XCTest
@testable import Mettage

final class MapAnnotationViewportTests: XCTestCase {
    func testBufferedEdgesAndOutsidePoints() {
        func contains(_ latitude: Double, _ longitude: Double) -> Bool {
            MapAnnotationViewport.contains(
                latitude: latitude, longitude: longitude,
                centerLatitude: 10, centerLongitude: 20,
                spanLatitude: 10, spanLongitude: 20
            )
        }
        XCTAssertTrue(contains(16, 32))
        XCTAssertTrue(contains(4, 8))
        XCTAssertFalse(contains(16.01, 20))
        XCTAssertFalse(contains(10, 32.01))
    }

    func testLongitudeWrapAndInvalidGeometry() {
        XCTAssertTrue(MapAnnotationViewport.contains(
            latitude: 0, longitude: -179,
            centerLatitude: 0, centerLongitude: 179,
            spanLatitude: 10, spanLongitude: 4
        ))
        XCTAssertFalse(MapAnnotationViewport.contains(
            latitude: 0, longitude: 0,
            centerLatitude: 0, centerLongitude: 0,
            spanLatitude: -1, spanLongitude: 10
        ))
    }
}
