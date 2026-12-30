import Foundation
import XCTest
@testable import Mettage

final class VideoTranscodeMatteTests: XCTestCase {
    func testGreenScreenSkipsVision() {
        XCTAssertTrue(VideoTranscodeMatte.preferChroma(isGreenScreen: true))
    }

    func testOtherBackdropsKeepVisionFirst() {
        XCTAssertFalse(VideoTranscodeMatte.preferChroma(isGreenScreen: false))
    }
}
