import XCTest
@testable import Mettage

final class PetVideoSlotKeepTests: XCTestCase {
    func testAllEligibilityAndPressureCombinations() {
        XCTAssertFalse(PetVideoSlotKeep.shouldRetainActionSlots(
            playbackEligible: false, memoryPressure: false
        ))
        XCTAssertFalse(PetVideoSlotKeep.shouldRetainActionSlots(
            playbackEligible: false, memoryPressure: true
        ))
        XCTAssertTrue(PetVideoSlotKeep.shouldRetainActionSlots(
            playbackEligible: true, memoryPressure: false
        ))
        XCTAssertFalse(PetVideoSlotKeep.shouldRetainActionSlots(
            playbackEligible: true, memoryPressure: true
        ))
    }
}
