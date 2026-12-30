import Foundation

enum TravelGuideMiniMapSnapshot {
    static func cacheKey(
        centerLat: Double,
        centerLng: Double,
        spanLat: Double,
        spanLng: Double,
        pointCount: Int,
        pixelWidth: Int,
        pixelHeight: Int
    ) -> String {
        func roundedFive(_ value: Double) -> Int64 {
            Int64((value * 100_000).rounded())
        }
        return "\(roundedFive(centerLat)):\(roundedFive(centerLng)):" +
            "\(roundedFive(spanLat)):\(roundedFive(spanLng)):" +
            "\(pointCount):\(pixelWidth)x\(pixelHeight)"
    }
}
