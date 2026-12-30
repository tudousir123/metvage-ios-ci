import Foundation

enum MapAnnotationViewport {
    static func contains(
        latitude: Double,
        longitude: Double,
        centerLatitude: Double,
        centerLongitude: Double,
        spanLatitude: Double,
        spanLongitude: Double,
        buffer: Double = 1.2
    ) -> Bool {
        guard latitude.isFinite, longitude.isFinite,
              centerLatitude.isFinite, centerLongitude.isFinite,
              spanLatitude.isFinite, spanLongitude.isFinite, buffer.isFinite,
              spanLatitude >= 0, spanLongitude >= 0, buffer >= 0 else {
            return false
        }
        let latitudeDistance = abs(latitude - centerLatitude)
        let longitudeDelta = abs(longitude - centerLongitude)
            .truncatingRemainder(dividingBy: 360)
        let longitudeDistance = min(longitudeDelta, 360 - longitudeDelta)
        return latitudeDistance <= spanLatitude * buffer / 2 &&
            longitudeDistance <= spanLongitude * buffer / 2
    }
}
