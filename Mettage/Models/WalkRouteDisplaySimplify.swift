import Foundation

enum WalkRouteDisplaySimplify {
    static func privacyTrimRange(
        cumulative: [Double],
        trimMeters: Double = 300
    ) -> Range<Int>? {
        guard cumulative.count >= 2, trimMeters >= 0,
              let total = cumulative.last,
              total > 2 * trimMeters else { return nil }

        var low = 0
        var high = cumulative.count
        while low < high {
            let mid = low + (high - low) / 2
            if cumulative[mid] < trimMeters { low = mid + 1 }
            else { high = mid }
        }
        let start = low
        low = start
        high = cumulative.count
        let endDistance = total - trimMeters
        while low < high {
            let mid = low + (high - low) / 2
            if cumulative[mid] <= endDistance { low = mid + 1 }
            else { high = mid }
        }
        guard low > start else { return nil }
        return start..<low
    }

    static func simplified<Point>(
        _ points: [Point],
        maxVertices: Int = 500
    ) -> [Point] {
        let limit = max(2, maxVertices)
        guard points.count > limit else { return points }
        let last = points.count - 1
        return (0..<limit).map { points[$0 * last / (limit - 1)] }
    }
}
