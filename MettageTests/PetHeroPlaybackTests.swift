import XCTest
@testable import Mettage

final class PetHeroPlaybackTests: XCTestCase {
    func testHeroEligibilityRequiresVisibleUncoveredProfile() {
        var mismatches: [Int] = []
        for mask in 0..<16 {
            let eligible = PetHeroPlayback.isEligible(
                tabActive: mask & 1 != 0, heroVisible: mask & 2 != 0,
                sheetPresented: mask & 4 != 0, detailDepth: mask & 8 != 0 ? 2 : 0
            )
            // Only both visible bits and no overlay bits may pass.
            if eligible != (mask == 3) { mismatches.append(mask) }
        }
        XCTAssertEqual(mismatches, [])
    }

    func testPlaybackRequiresAllThreeSignals() {
        var allowed: [Int] = []
        for mask in 0..<8 {
            if PetHeroPlayback.shouldPlay(
                appeared: mask & 1 != 0, eligible: mask & 2 != 0, sceneActive: mask & 4 != 0
            ) { allowed.append(mask) }
        }
        XCTAssertEqual(allowed, [7])
    }

    func testReturningToForegroundDoesNotRestartHiddenPet() {
        let events = [(true, true, true), (true, false, true), (true, false, false),
                      (true, false, true), (true, true, true), (false, true, true)]
        let decisions = events.map { PetHeroPlayback.shouldPlay(appeared: $0.0, eligible: $0.1, sceneActive: $0.2) }
        XCTAssertEqual(decisions, [true, false, false, false, true, false])
    }
}
