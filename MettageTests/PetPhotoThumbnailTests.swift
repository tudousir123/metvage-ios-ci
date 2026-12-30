import XCTest
import ImageIO
import CoreGraphics
@testable import Mettage

final class PetPhotoThumbnailTests: XCTestCase {
    func testOversizedImageLongestSideIsCappedAt1024() throws {
        let data = try XCTUnwrap(makePNG(width: 2400, height: 1200, red: 0.8, green: 0.2, blue: 0.1))
        let image = try XCTUnwrap(PetPhotoThumbnail.decode(data))
        XCTAssertEqual(image.width, 1024)
        XCTAssertEqual(image.height, 512)
        XCTAssertLessThanOrEqual(max(image.width, image.height), 1024)
    }

    func testRequestedCapAbove1024StillStopsAt1024() throws {
        let data = try XCTUnwrap(makePNG(width: 3000, height: 2000, red: 0.1, green: 0.4, blue: 0.9))
        let image = try XCTUnwrap(PetPhotoThumbnail.decode(data, maxPixelSize: 4096))
        XCTAssertEqual(image.width, 1024)
        XCTAssertEqual(image.height, 683)
        XCTAssertLessThanOrEqual(max(image.width, image.height), 1024)
    }

    func testSmallImageIsNotUpscaled() throws {
        let data = try XCTUnwrap(makePNG(width: 400, height: 300, red: 0.2, green: 0.7, blue: 0.3))
        let image = try XCTUnwrap(PetPhotoThumbnail.decode(data))
        XCTAssertEqual(image.width, 400)
        XCTAssertEqual(image.height, 300)
    }

    func testExplicitLowerCapIsHonoredWhenPositive() throws {
        let data = try XCTUnwrap(makePNG(width: 800, height: 600, red: 0.5, green: 0.5, blue: 0.1))
        let image = try XCTUnwrap(PetPhotoThumbnail.decode(data, maxPixelSize: 200))
        XCTAssertEqual(image.width, 200)
        XCTAssertEqual(image.height, 150)
    }

    func testOrientationSixSwapsDisplayedSize() throws {
        let data = try XCTUnwrap(makeJPEG(width: 400, height: 200, orientation: 6))
        let image = try XCTUnwrap(PetPhotoThumbnail.decode(data))
        XCTAssertEqual(image.width, 200)
        XCTAssertEqual(image.height, 400)
    }

    func testFirstFrameOnlyFromMultiFrameGIF() throws {
        let data = try XCTUnwrap(makeTwoFrameGIF(
            first: (80, 40, 0.95, 0.1, 0.1),
            second: (80, 40, 0.1, 0.1, 0.95)
        ))
        let image = try XCTUnwrap(PetPhotoThumbnail.decode(data))
        XCTAssertEqual(image.width, 80)
        XCTAssertEqual(image.height, 40)
        let sample = try XCTUnwrap(samplePixel(image, x: 4, y: 4))
        XCTAssertGreaterThan(sample.0, 180)
        XCTAssertLessThan(sample.2, 80)
    }

    func testEmptyInvalidAndNonpositiveCapReturnNil() {
        XCTAssertNil(PetPhotoThumbnail.decode(Data()))
        XCTAssertNil(PetPhotoThumbnail.decode(Data("not-an-image".utf8)))
        let png = makePNG(width: 32, height: 32, red: 0.2, green: 0.2, blue: 0.2)
        XCTAssertNotNil(png)
        XCTAssertNil(PetPhotoThumbnail.decode(png!, maxPixelSize: 0))
        XCTAssertNil(PetPhotoThumbnail.decode(png!, maxPixelSize: -8))
    }

    private func makePNG(width: Int, height: Int, red: CGFloat, green: CGFloat, blue: CGFloat) -> Data? {
        guard let image = makeSolidImage(width: width, height: height, red: red, green: green, blue: blue) else {
            return nil
        }
        return encode(image, type: "public.png" as CFString, properties: nil)
    }

    private func makeJPEG(width: Int, height: Int, orientation: Int) -> Data? {
        guard let image = makeSolidImage(width: width, height: height, red: 0.9, green: 0.2, blue: 0.1) else {
            return nil
        }
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation
        ]
        return encode(image, type: "public.jpeg" as CFString, properties: properties)
    }

    private func makeTwoFrameGIF(
        first: (Int, Int, CGFloat, CGFloat, CGFloat),
        second: (Int, Int, CGFloat, CGFloat, CGFloat)
    ) -> Data? {
        guard let firstImage = makeSolidImage(
            width: first.0, height: first.1, red: first.2, green: first.3, blue: first.4
        ), let secondImage = makeSolidImage(
            width: second.0, height: second.1, red: second.2, green: second.3, blue: second.4
        ) else {
            return nil
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, "com.compuserve.gif" as CFString, 2, nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, firstImage, nil)
        CGImageDestinationAddImage(destination, secondImage, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private func makeSolidImage(
        width: Int,
        height: Int,
        red: CGFloat,
        green: CGFloat,
        blue: CGFloat
    ) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private func encode(_ image: CGImage, type: CFString, properties: [CFString: Any]?) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary?)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private func samplePixel(_ image: CGImage, x: Int, y: Int) -> (UInt8, UInt8, UInt8)? {
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            guard let context = CGContext(
                data: base,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return false
            }
            context.interpolationQuality = .none
            context.translateBy(x: CGFloat(-x), y: CGFloat(-y))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        return (pixel[0], pixel[1], pixel[2])
    }
}
