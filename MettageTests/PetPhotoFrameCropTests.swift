import CoreGraphics
import XCTest
@testable import Mettage

final class PetPhotoFrameCropTests: XCTestCase {
    private let pixels: [UInt8] = (1...6).flatMap {
        [UInt8($0), 0, 0, 255]
    }

    func testRoundedCropCopiesIndependentPixels() throws {
        let crop = try XCTUnwrap(PetPhotoFrameCrop.copy(
            pixels: pixels, width: 3, height: 2,
            cropRect: CGRect(x: 1.2, y: 0.1, width: 1.1, height: 1.2)
        ))
        XCTAssertEqual(crop.width, 2)
        XCTAssertEqual(crop.height, 2)
        XCTAssertEqual(stride(from: 0, to: crop.pixels.count, by: 4)
            .map { crop.pixels[$0] }, [2, 3, 5, 6])
        var original = pixels
        original[4] = 99
        XCTAssertEqual(crop.pixels[0], 2)
    }

    func testClampsAndRejectsEmptyOrOutOfBounds() throws {
        let crop = try XCTUnwrap(PetPhotoFrameCrop.copy(
            pixels: pixels, width: 3, height: 2,
            cropRect: CGRect(x: -1.1, y: -1, width: 3.1, height: 3)
        ))
        XCTAssertEqual(crop.width, 2)
        XCTAssertEqual(crop.height, 2)
        XCTAssertEqual(stride(from: 0, to: crop.pixels.count, by: 4)
            .map { crop.pixels[$0] }, [1, 2, 4, 5])
        XCTAssertNil(PetPhotoFrameCrop.copy(
            pixels: [], width: 0, height: 0, cropRect: .zero
        ))
        XCTAssertNil(PetPhotoFrameCrop.copy(
            pixels: pixels, width: 3, height: 2,
            cropRect: CGRect(x: 5, y: 0, width: 2, height: 2)
        ))
    }
}
