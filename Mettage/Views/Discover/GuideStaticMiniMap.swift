import MapKit
import SwiftUI
import UIKit

private final class CachedGuideMiniMap: NSObject {
    let image: UIImage
    let start: CGPoint
    let end: CGPoint

    init(image: UIImage, start: CGPoint, end: CGPoint) {
        self.image = image
        self.start = start
        self.end = end
    }
}

@MainActor
private enum GuideMiniMapImageCache {
    static let images = NSCache<NSString, CachedGuideMiniMap>()
}

struct GuideStaticMiniMap: View {
    let region: MKCoordinateRegion
    let routeDisplayCoords: [CLLocationCoordinate2D]
    let displayCoord: CLLocationCoordinate2D

    @State private var tile: CachedGuideMiniMap?
    @State private var requestedKey: String?
    @State private var snapshotter: MKMapSnapshotter?
    @State private var snapshotTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geometry in
            let scale = UIScreen.main.scale
            let pixelWidth = max(1, Int((geometry.size.width * scale).rounded()))
            let pixelHeight = max(1, Int((geometry.size.height * scale).rounded()))
            let pixelSize = CGSize(width: pixelWidth, height: pixelHeight)
            let key = TravelGuideMiniMapSnapshot.cacheKey(
                centerLat: region.center.latitude,
                centerLng: region.center.longitude,
                spanLat: region.span.latitudeDelta,
                spanLng: region.span.longitudeDelta,
                pointCount: routeDisplayCoords.count,
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight
            )

            ZStack {
                if let tile {
                    Image(uiImage: tile.image)
                        .resizable()
                        .scaledToFill()
                    marker(
                        at: CGPoint(
                            x: tile.start.x * geometry.size.width,
                            y: tile.start.y * geometry.size.height
                        ),
                        size: 30,
                        fill: Theme.action,
                        icon: "pawprint.fill",
                        iconSize: 13
                    )
                    if routeDisplayCoords.count >= 2 {
                        marker(
                            at: CGPoint(
                                x: tile.end.x * geometry.size.width,
                                y: tile.end.y * geometry.size.height
                            ),
                            size: 24,
                            fill: Theme.hero,
                            icon: "flag.checkered",
                            iconSize: 10
                        )
                    }
                } else {
                    Theme.canvas
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .onAppear { load(key: key, pixelSize: pixelSize) }
            .onChange(of: key) { _, newKey in
                load(key: newKey, pixelSize: pixelSize)
            }
            .onDisappear { cancelSnapshot() }
        }
    }

    private func marker(
        at point: CGPoint,
        size: CGFloat,
        fill: Color,
        icon: String,
        iconSize: CGFloat
    ) -> some View {
        ZStack {
            Circle()
                .fill(fill)
                .frame(width: size, height: size)
            Circle()
                .strokeBorder(.white, lineWidth: size >= 30 ? 2 : 1.8)
                .frame(width: size, height: size)
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .bold))
                .foregroundStyle(.white)
        }
        .position(point)
        .allowsHitTesting(false)
    }

    @MainActor
    private func cancelSnapshot() {
        snapshotTask?.cancel()
        snapshotter?.cancel()
        snapshotTask = nil
        snapshotter = nil
        requestedKey = nil
    }

    @MainActor
    private func load(key: String, pixelSize: CGSize) {
        guard requestedKey != key else { return }
        cancelSnapshot()
        requestedKey = key
        if let cached = GuideMiniMapImageCache.images.object(forKey: key as NSString) {
            tile = cached
            return
        }
        tile = nil
        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = pixelSize
        options.scale = 1
        let worker = MKMapSnapshotter(options: options)
        snapshotter = worker
        let coordinates = routeDisplayCoords
        let startCoordinate = coordinates.first ?? displayCoord
        let endCoordinate = coordinates.last ?? displayCoord

        snapshotTask = Task { @MainActor in
            do {
                let snapshot = try await worker.start()
                guard !Task.isCancelled, requestedKey == key else { return }
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let renderer = UIGraphicsImageRenderer(size: pixelSize, format: format)
                let image = renderer.image { _ in
                    snapshot.image.draw(at: .zero)
                    if coordinates.count >= 2 {
                        let route = UIBezierPath()
                        for (index, coordinate) in coordinates.enumerated() {
                            let point = snapshot.point(for: coordinate)
                            if index == 0 {
                                route.move(to: point)
                            } else {
                                route.addLine(to: point)
                            }
                        }
                        route.lineWidth = 4.5 * UIScreen.main.scale
                        route.lineCapStyle = .round
                        route.lineJoinStyle = .round
                        routeStrokeColor().setStroke()
                        route.stroke()
                    }
                }
                let start = snapshot.point(for: startCoordinate)
                let end = snapshot.point(for: endCoordinate)
                let cached = CachedGuideMiniMap(
                    image: image,
                    start: CGPoint(x: start.x / pixelSize.width, y: start.y / pixelSize.height),
                    end: CGPoint(x: end.x / pixelSize.width, y: end.y / pixelSize.height)
                )
                GuideMiniMapImageCache.images.setObject(cached, forKey: key as NSString)
                tile = cached
                snapshotter = nil
                snapshotTask = nil
            } catch {
                if requestedKey == key {
                    snapshotter = nil
                    snapshotTask = nil
                }
            }
        }
    }

    private func routeStrokeColor() -> UIColor {
        UIColor { trait in
            let base = trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.455, green: 0.569, blue: 0.322, alpha: 1)
                : UIColor(red: 0.314, green: 0.388, blue: 0.196, alpha: 1)
            return base.withAlphaComponent(0.68)
        }
    }
}
