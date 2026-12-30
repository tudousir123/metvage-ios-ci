import XCTest
import CoreLocation
@testable import Mettage

final class CoordinateTransformTests: XCTestCase {
    func testIsInMainlandChina() {
        // Mainland China cities
        XCTAssertTrue(CoordinateTransform.isInMainlandChina(lat: 31.2304, lng: 121.4737), "Shanghai should be in Mainland China")
        XCTAssertTrue(CoordinateTransform.isInMainlandChina(lat: 39.9042, lng: 116.4074), "Beijing should be in Mainland China")

        // European / overseas cities
        XCTAssertFalse(CoordinateTransform.isInMainlandChina(lat: 51.5074, lng: -0.1278), "London should be outside Mainland China")
        XCTAssertFalse(CoordinateTransform.isInMainlandChina(lat: 48.8566, lng: 2.3522), "Paris should be outside Mainland China")
        XCTAssertFalse(CoordinateTransform.isInMainlandChina(lat: 52.5200, lng: 13.4050), "Berlin should be outside Mainland China")
    }

    func testOverseasCoordinatesPassThroughUnchanged() {
        let overseasPoints: [(name: String, lat: Double, lng: Double)] = [
            ("London", 51.5074, -0.1278),
            ("Paris", 48.8566, 2.3522),
            ("Berlin", 52.5200, 13.4050),
        ]

        for point in overseasPoints {
            let gcj = CoordinateTransform.wgs84ToGcj02(lat: point.lat, lng: point.lng)
            XCTAssertEqual(gcj.latitude, point.lat, accuracy: 1e-12, "\(point.name) wgs84ToGcj02 lat should pass through")
            XCTAssertEqual(gcj.longitude, point.lng, accuracy: 1e-12, "\(point.name) wgs84ToGcj02 lng should pass through")

            let wgs = CoordinateTransform.gcj02ToWgs84(lat: point.lat, lng: point.lng)
            XCTAssertEqual(wgs.latitude, point.lat, accuracy: 1e-12, "\(point.name) gcj02ToWgs84 lat should pass through")
            XCTAssertEqual(wgs.longitude, point.lng, accuracy: 1e-12, "\(point.name) gcj02ToWgs84 lng should pass through")

            let coord = CLLocationCoordinate2D(latitude: point.lat, longitude: point.lng)
            let display = CoordinateTransform.displayCoordinate(fromWGS84: coord)
            let back = CoordinateTransform.wgs84Coordinate(fromDisplay: display)
            XCTAssertEqual(back.latitude, point.lat, accuracy: 1e-12)
            XCTAssertEqual(back.longitude, point.lng, accuracy: 1e-12)
        }
    }

    func testMainlandChinaTransformOffsetAndRoundTrip() {
        let shanghaiLat = 31.2304
        let shanghaiLng = 121.4737

        let gcj = CoordinateTransform.wgs84ToGcj02(lat: shanghaiLat, lng: shanghaiLng)
        let offsetMeters = CoordinateTransform.distanceMeters(
            from: (shanghaiLat, shanghaiLng),
            to: (gcj.latitude, gcj.longitude)
        )

        XCTAssertGreaterThan(offsetMeters, 100, "Shanghai GCJ-02 offset should be > 100m, got \(offsetMeters)m")
        XCTAssertLessThan(offsetMeters, 800, "Shanghai GCJ-02 offset should be < 800m, got \(offsetMeters)m")

        let roundTrip = CoordinateTransform.gcj02ToWgs84(lat: gcj.latitude, lng: gcj.longitude)
        XCTAssertEqual(roundTrip.latitude, shanghaiLat, accuracy: 0.0001, "Round-trip latitude should be within ~0.0001 deg")
        XCTAssertEqual(roundTrip.longitude, shanghaiLng, accuracy: 0.0001, "Round-trip longitude should be within ~0.0001 deg")

        let roundTripErrorMeters = CoordinateTransform.distanceMeters(
            from: (shanghaiLat, shanghaiLng),
            to: (roundTrip.latitude, roundTrip.longitude)
        )
        XCTAssertLessThan(roundTripErrorMeters, 15, "Round-trip error should be within ~10m, got \(roundTripErrorMeters)m")
    }

    func testWalkPrivacyTrimmerDistanceCalculation() {
        XCTAssertEqual(WalkPrivacyTrimmer.totalDistanceMeters(of: []), 0)
        XCTAssertEqual(
            WalkPrivacyTrimmer.totalDistanceMeters(of: [
                WalkRoutePointDto(lat: 31.2304, lng: 121.4737, timestamp: nil),
            ]),
            0
        )

        // Straight north-south path: 10 segments * 0.0009 deg lat ≈ 1000m
        let points = makeStraightNorthPath(startLat: 31.2304, startLng: 121.4737, segments: 10, deltaLatPerSegment: 0.0009)
        let totalMeters = WalkPrivacyTrimmer.totalDistanceMeters(of: points)

        XCTAssertEqual(totalMeters, 1000, accuracy: 50, "10 x 0.0009 deg latitude path should be ~1000m, got \(totalMeters)m")
    }

    func testWalkPrivacyTrimmerTrimsStartAndEndOnLongPath() throws {
        // Straight north-south path: 20 segments * 0.00045 deg lat ≈ 1000m (~50m per segment)
        let points = makeStraightNorthPath(startLat: 31.2304, startLng: 121.4737, segments: 20, deltaLatPerSegment: 0.00045)
        let originalTotal = WalkPrivacyTrimmer.totalDistanceMeters(of: points)
        XCTAssertGreaterThan(originalTotal, 900)

        let trimmed = WalkPrivacyTrimmer.trimRoutePoints(points, trimMeters: 300)
        XCTAssertFalse(trimmed.isEmpty, "A ~1000m path trimmed by 300m on each end should retain middle points")
        XCTAssertLessThan(trimmed.count, points.count, "Trimmed path should have fewer points than original")
        XCTAssertNotEqual(trimmed.first, points.first, "Start point must be removed for home privacy")
        XCTAssertNotEqual(trimmed.last, points.last, "End point must be removed for home privacy")

        let firstPoint = try XCTUnwrap(trimmed.first)
        let lastPoint = try XCTUnwrap(trimmed.last)
        let startTrimmedDist = CoordinateTransform.distanceMeters(
            from: (points[0].lat, points[0].lng),
            to: (firstPoint.lat, firstPoint.lng)
        )
        let endTrimmedDist = CoordinateTransform.distanceMeters(
            from: (points[points.count - 1].lat, points[points.count - 1].lng),
            to: (lastPoint.lat, lastPoint.lng)
        )
        XCTAssertGreaterThanOrEqual(startTrimmedDist, 295, "First retained point should be >= ~300m from start")
        XCTAssertGreaterThanOrEqual(endTrimmedDist, 295, "Last retained point should be >= ~300m from end")

        let trimmedDistance = WalkPrivacyTrimmer.totalDistanceMeters(of: trimmed)
        XCTAssertGreaterThan(trimmedDistance, 250, "Trimmed middle segment should be ~400m")
        XCTAssertLessThan(trimmedDistance, 450, "Trimmed middle segment should be ~400m")
    }

    func testWalkPrivacyTrimmerReturnsEmptyForShortPath() {
        // 5 segments * 0.0009 deg lat ≈ 500m (< 600m = 2 * 300m)
        let shortPoints = makeStraightNorthPath(startLat: 31.2304, startLng: 121.4737, segments: 5, deltaLatPerSegment: 0.0009)
        XCTAssertLessThan(WalkPrivacyTrimmer.totalDistanceMeters(of: shortPoints), 600)

        let trimmed = WalkPrivacyTrimmer.trimRoutePoints(shortPoints, trimMeters: 300)
        XCTAssertTrue(trimmed.isEmpty, "Paths shorter than 2 * trimMeters (600m) must return empty to protect home coordinates")
        XCTAssertTrue(WalkPrivacyTrimmer.trimRoutePoints([], trimMeters: 300).isEmpty)
        XCTAssertTrue(WalkPrivacyTrimmer.trimRoutePoints([shortPoints[0]], trimMeters: 300).isEmpty)
    }

    // MARK: - Helpers

    private func makeStraightNorthPath(
        startLat: Double,
        startLng: Double,
        segments: Int,
        deltaLatPerSegment: Double
    ) -> [WalkRoutePointDto] {
        (0...segments).map { idx in
            WalkRoutePointDto(
                lat: startLat + Double(idx) * deltaLatPerSegment,
                lng: startLng,
                timestamp: nil
            )
        }
    }
}
