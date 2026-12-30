// Behavioral XCTest; the existing AlbumOutputRecheck tests remain intact.
import XCTest
@testable import Mettage

final class AlbumOutputSelectionTests: XCTestCase {
    private let pet = UUID()
    private let excluded = UUID()

    private func selection(
        petId: UUID? = nil, mode: String = "month", period: String = "2026-12",
        index: Int = 0, entries: [String] = ["a:0", "a:1", "b:0"],
        exclusions: Set<UUID> = [], generation: UInt = 7
    ) -> AlbumOutputSelection {
        .init(petId: petId ?? pet, periodModeRaw: mode,
              activePeriodId: period, pageIndex: index,
              entryIds: entries, excludedPostIds: exclusions,
              generation: generation)
    }

    func testUnchangedSelectionIncludingMultiplePhotosPasses() {
        let tapped = selection()
        XCTAssertTrue(AlbumOutputSelection.shouldFinish(started: tapped, now: tapped))
    }

    func testOldPageIsRejectedEvenThoughMonthAndPostsStillExist() {
        let tapped = selection() // Page 0: three entries.
        let visible = selection(index: 1, entries: ["c:0"]) // Page 1.
        XCTAssertFalse(AlbumOutputSelection.shouldFinish(started: tapped, now: visible))
        XCTAssertFalse(AlbumOutputSelection.shouldFinish(started: tapped, now: nil))
    }

    func testEverySelectionFieldIncludingEntryOrderMustMatch() {
        let tapped = selection()
        let changes = [
            selection(petId: UUID()),
            selection(mode: "year"),
            selection(period: "2026"),
            selection(index: 1),
            selection(entries: ["a:1", "a:0", "b:0"]),
            selection(entries: ["a:0", "b:0"]),
            selection(exclusions: [excluded])
        ]
        for changed in changes {
            XCTAssertFalse(AlbumOutputSelection.shouldFinish(
                started: tapped, now: changed
            ))
        }
    }

    func testSwitchingBackCannotReviveOldTap() {
        let tappedA = selection(generation: 7)
        let b = selection(index: 1, entries: ["c:0"], generation: 8)
        let returnedA = selection(generation: 9)
        XCTAssertFalse(AlbumOutputSelection.shouldFinish(started: tappedA, now: b))
        XCTAssertTrue(tappedA.sameSelection(as: returnedA))
        XCTAssertFalse(AlbumOutputSelection.shouldFinish(
            started: tappedA, now: returnedA
        ))
    }
}
