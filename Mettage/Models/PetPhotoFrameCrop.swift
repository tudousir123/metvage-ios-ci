import CoreGraphics

enum PetPhotoFrameCrop {
    struct Copy {
        let pixels: [UInt8]
        let width: Int
        let height: Int
    }

    static func copy(
        pixels: [UInt8], width: Int, height: Int, cropRect: CGRect
    ) -> Copy? {
        guard width > 0, height > 0,
              cropRect.origin.x.isFinite, cropRect.origin.y.isFinite,
              cropRect.width.isFinite, cropRect.height.isFinite,
              cropRect.width > 0, cropRect.height > 0 else { return nil }
        let (area, areaOverflow) = width.multipliedReportingOverflow(by: height)
        guard !areaOverflow else { return nil }
        let (byteCount, byteOverflow) = area.multipliedReportingOverflow(by: 4)
        guard !byteOverflow, pixels.count == byteCount else { return nil }

        let originX = cropRect.origin.x.rounded(.down)
        let originY = cropRect.origin.y.rounded(.down)
        let x0 = Int(max(0, min(CGFloat(width), originX)))
        let y0 = Int(max(0, min(CGFloat(height), originY)))
        let x1 = Int(max(0, min(CGFloat(width),
                                originX + cropRect.width.rounded(.up))))
        let y1 = Int(max(0, min(CGFloat(height),
                                originY + cropRect.height.rounded(.up))))
        guard x1 > x0, y1 > y0 else { return nil }

        let croppedWidth = x1 - x0
        let croppedHeight = y1 - y0
        var output = [UInt8](repeating: 0, count: croppedWidth * croppedHeight * 4)
        for row in 0..<croppedHeight {
            let source = ((y0 + row) * width + x0) * 4
            let destination = row * croppedWidth * 4
            for byte in 0..<(croppedWidth * 4) {
                output[destination + byte] = pixels[source + byte]
            }
        }
        return Copy(pixels: output, width: croppedWidth, height: croppedHeight)
    }
}
