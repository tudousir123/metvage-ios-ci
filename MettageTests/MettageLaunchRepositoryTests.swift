import XCTest
@testable import Mettage

final class MettageLaunchRepositoryTests: XCTestCase {
    func testOfflineUsesLocalDemo() {
        XCTAssertEqual(MettageLaunchRepository.kind(offlineDemoMode: true), .localDemo)
    }

    func testOnlineUsesRemote() {
        XCTAssertEqual(MettageLaunchRepository.kind(offlineDemoMode: false), .remote)
    }
}
