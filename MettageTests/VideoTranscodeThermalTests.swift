import Foundation
import XCTest
@testable import Mettage

final class VideoTranscodeThermalTests: XCTestCase {
    func testForegroundAllowsNominalAndFairOnly() {
        XCTAssertTrue(VideoTranscodeThermal.shouldStart(
            thermal: .nominal, isBackground: false
        ))
        XCTAssertTrue(VideoTranscodeThermal.shouldStart(
            thermal: .fair, isBackground: false
        ))
        XCTAssertFalse(VideoTranscodeThermal.shouldStart(
            thermal: .serious, isBackground: false
        ))
        XCTAssertFalse(VideoTranscodeThermal.shouldStart(
            thermal: .critical, isBackground: false
        ))
    }

    func testBackgroundRejectsEveryThermalState() {
        for state: ProcessInfo.ThermalState in
            [.nominal, .fair, .serious, .critical] {
            XCTAssertFalse(VideoTranscodeThermal.shouldStart(
                thermal: state, isBackground: true
            ))
        }
    }
}
