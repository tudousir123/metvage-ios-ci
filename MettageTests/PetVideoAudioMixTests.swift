import Foundation
import XCTest
@testable import Mettage

final class PetVideoAudioMixTests: XCTestCase {
    func testAmbientMixingPolicy() {
        XCTAssertEqual(PetVideoAudioMix.categoryName, "ambient")
        XCTAssertTrue(PetVideoAudioMix.mixWithOthers)
    }
}
