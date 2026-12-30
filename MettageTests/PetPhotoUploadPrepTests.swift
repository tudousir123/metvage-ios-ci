import XCTest
import ImageIO
import CoreGraphics
@testable import Mettage

final class PetPhotoUploadPrepTests: XCTestCase {
    func testOversizedImageLongestSideIsCappedAt2048() throws {
        let original = try png(width: 2400, height: 1600, seed: 7)
        let jpeg = try XCTUnwrap(PetPhotoUploadPrep.jpeg(original))
        let image = try decodedImage(jpeg)
        XCTAssertLessThanOrEqual(max(image.width, image.height), 2048)
        XCTAssertEqual(image.width, 2048)
        XCTAssertEqual(image.height, 1365)
        XCTAssertEqual(uti(jpeg), "public.jpeg")
        XCTAssertLessThan(jpeg.count, original.count / 2)
    }

    func testRequestedCapAbove2048StillStopsAt2048() throws {
        let original = try png(width: 3000, height: 2000, seed: 11)
        let jpeg = try XCTUnwrap(PetPhotoUploadPrep.jpeg(original, maxPixelSize: 4096))
        let image = try decodedImage(jpeg)
        XCTAssertEqual(image.width, 2048)
        XCTAssertEqual(image.height, 1365)
        XCTAssertLessThanOrEqual(max(image.width, image.height), 2048)
    }

    func testSmallImageIsNotUpscaled() throws {
        let original = try png(width: 400, height: 300, seed: 3)
        let jpeg = try XCTUnwrap(PetPhotoUploadPrep.jpeg(original))
        let image = try decodedImage(jpeg)
        XCTAssertEqual(image.width, 400)
        XCTAssertEqual(image.height, 300)
    }

    func testExplicitLowerCapIsHonoredWhenPositive() throws {
        let original = try png(width: 800, height: 600, seed: 5)
        let jpeg = try XCTUnwrap(PetPhotoUploadPrep.jpeg(original, maxPixelSize: 200))
        let image = try decodedImage(jpeg)
        XCTAssertEqual(image.width, 200)
        XCTAssertEqual(image.height, 150)
    }

    func testEmptyInvalidAndNonpositiveCapReturnNil() {
        XCTAssertNil(PetPhotoUploadPrep.jpeg(Data()))
        XCTAssertNil(PetPhotoUploadPrep.jpeg(Data("not an image".utf8)))
        XCTAssertNil(PetPhotoUploadPrep.jpeg(Data([1]), maxPixelSize: 0))
        let png = try? png(width: 32, height: 32, seed: 1)
        XCTAssertNotNil(png)
        XCTAssertNil(PetPhotoUploadPrep.jpeg(png!, maxPixelSize: 0))
        XCTAssertNil(PetPhotoUploadPrep.jpeg(png!, maxPixelSize: -8))
    }

    func testMultipleInputsRetainOrder() throws {
        let first = try png(width: 32, height: 32, seed: 1)
        let second = try png(width: 32, height: 32, seed: 2)
        let inputs = [first, second, first]
        let outputs = try inputs.map { try XCTUnwrap(PetPhotoUploadPrep.jpeg($0)) }
        XCTAssertEqual(outputs[0], outputs[2])
        XCTAssertNotEqual(outputs[0], outputs[1])
    }

    private func png(width: Int, height: Int, seed: UInt32) throws -> Data {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        var state = seed
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            state = state &* 1_664_525 &+ 1_013_904_223
            pixels[offset] = UInt8(truncatingIfNeeded: state >> 16)
            pixels[offset + 1] = UInt8(truncatingIfNeeded: state >> 8)
            pixels[offset + 2] = UInt8(truncatingIfNeeded: state)
        }
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try XCTUnwrap(context.makeImage())
        let output = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            output, "public.png" as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func decodedImage(_ data: Data) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func uti(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String? else {
            return nil
        }
        return type
    }
}
