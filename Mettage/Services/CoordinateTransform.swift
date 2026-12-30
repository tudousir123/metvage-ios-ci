import Foundation
import CoreLocation

/// Coordinate conversion & privacy-trimming helpers per ADR-001:
/// - Backend PostgreSQL/PostGIS ALWAYS stores WGS-84.
/// - Apple MapKit renders GCJ-02 inside Mainland China and WGS-84 in Europe/overseas.
enum CoordinateTransform {
    private static let a: Double = 6378245.0
    private static let ee: Double = 0.00669342162296594323

    /// Approximate bounding check for Mainland China (excludes overseas/Europe).
    static func isInMainlandChina(lat: Double, lng: Double) -> Bool {
        lat >= 18.0 && lat <= 53.55 && lng >= 73.66 && lng <= 135.05
    }

    static func wgs84ToGcj02(lat: Double, lng: Double) -> CLLocationCoordinate2D {
        guard isInMainlandChina(lat: lat, lng: lng) else {
            return CLLocationCoordinate2D(latitude: lat, longitude: lng)
        }
        var dLat = transformLat(x: lng - 105.0, y: lat - 35.0)
        var dLng = transformLng(x: lng - 105.0, y: lat - 35.0)
        let radLat = lat / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        dLng = (dLng * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)
        return CLLocationCoordinate2D(latitude: lat + dLat, longitude: lng + dLng)
    }

    static func gcj02ToWgs84(lat: Double, lng: Double) -> CLLocationCoordinate2D {
        guard isInMainlandChina(lat: lat, lng: lng) else {
            return CLLocationCoordinate2D(latitude: lat, longitude: lng)
        }
        let gcj = wgs84ToGcj02(lat: lat, lng: lng)
        let dLat = gcj.latitude - lat
        let dLng = gcj.longitude - lng
        return CLLocationCoordinate2D(latitude: lat - dLat, longitude: lng - dLng)
    }

    /// Converts a backend WGS-84 coordinate for rendering on Apple MapKit.
    static func displayCoordinate(fromWGS84 coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        wgs84ToGcj02(lat: coordinate.latitude, lng: coordinate.longitude)
    }

    /// Converts a MapKit display coordinate back to WGS-84 before submitting to the backend.
    static func wgs84Coordinate(fromDisplay coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        gcj02ToWgs84(lat: coordinate.latitude, lng: coordinate.longitude)
    }

    /// Haversine distance in meters between two WGS-84 coordinates.
    static func distanceMeters(
        from a: (lat: Double, lng: Double),
        to b: (lat: Double, lng: Double)
    ) -> Double {
        let locA = CLLocation(latitude: a.lat, longitude: a.lng)
        let locB = CLLocation(latitude: b.lat, longitude: b.lng)
        return locA.distance(from: locB)
    }

    private static func transformLat(x: Double, y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLng(x: Double, y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }
}

/// Client-side preview of the 300m start/end privacy trim rule (ADR-001).
/// If total distance is shorter than `2 * trimMeters`, returns empty so exact home coordinates are never shown.
enum WalkPrivacyTrimmer {
    static func totalDistanceMeters(of points: [WalkRoutePointDto]) -> Double {
        guard points.count >= 2 else { return 0 }
        var total: Double = 0
        for idx in 1..<points.count {
            total += CoordinateTransform.distanceMeters(
                from: (points[idx - 1].lat, points[idx - 1].lng),
                to: (points[idx].lat, points[idx].lng)
            )
        }
        return total
    }

    static func trimRoutePoints(
        _ points: [WalkRoutePointDto],
        trimMeters: Double = 300
    ) -> [WalkRoutePointDto] {
        guard points.count >= 2 else { return [] }
        let total = totalDistanceMeters(of: points)
        guard total > trimMeters * 2 else { return [] }

        var cumulative: [Double] = [0]
        for idx in 1..<points.count {
            let seg = CoordinateTransform.distanceMeters(
                from: (points[idx - 1].lat, points[idx - 1].lng),
                to: (points[idx].lat, points[idx].lng)
            )
            cumulative.append(cumulative[idx - 1] + seg)
        }

        let startThreshold = trimMeters
        let endThreshold = total - trimMeters
        var trimmed: [WalkRoutePointDto] = []
        for idx in 0..<points.count {
            if cumulative[idx] >= startThreshold && cumulative[idx] <= endThreshold {
                trimmed.append(points[idx])
            }
        }
        return trimmed
    }
}
