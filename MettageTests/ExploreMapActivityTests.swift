import XCTest
@testable import Mettage

final class ExploreMapActivityTests: XCTestCase {
    func testOnlyVisibleForegroundMapCanReadLiveWalk() {
        for flags in 0..<8 {
            let active = ExploreMapActivity(tabActive: flags & 1 != 0,
                                            sceneActive: flags & 2 != 0,
                                            appeared: flags & 4 != 0)
            XCTAssertEqual(active.isLive, flags == 7, "visibility mask: \(flags)")
            var reads = 0
            let shown = active.liveValue({ reads += 1; return 42 }(), fallback: 0)
            XCTAssertEqual(shown, flags == 7 ? 42 : 0)
            XCTAssertEqual(reads, flags == 7 ? 1 : 0)
        }
    }

    func testForegroundDoesNotSubscribeUntilMapTabReturns() {
        var recording = true
        var distance = 12
        let hidden = ExploreMapActivity(tabActive: false, sceneActive: true, appeared: true)
        XCTAssertFalse(hidden.liveValue(recording, fallback: false))
        distance += 6
        let visible = ExploreMapActivity(tabActive: true, sceneActive: true, appeared: true)
        XCTAssertEqual(visible.liveValue(distance, fallback: 0), 18)
        XCTAssertTrue(visible.liveValue(recording, fallback: false))
        recording = false
        XCTAssertFalse(visible.liveValue(recording, fallback: false))
    }
}
