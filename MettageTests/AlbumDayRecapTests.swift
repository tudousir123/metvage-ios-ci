import XCTest
@testable import Mettage

final class AlbumDayRecapTests: XCTestCase {
    private func calendar(_ timeZone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone)!
        return calendar
    }

    private func date(
        _ year: Int, _ month: Int, _ day: Int,
        _ hour: Int = 12, _ minute: Int = 0,
        in calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day,
            hour: hour, minute: minute
        ))!
    }

    func testEmptyAndGuestHaveNoRecap() {
        let local = calendar("Asia/Shanghai")
        XCTAssertNil(AlbumDayRecap.make(dates: [], isOwner: true, calendar: local))
        XCTAssertNil(AlbumDayRecap.make(
            dates: [date(2025, 6, 1, in: local)],
            isOwner: false, calendar: local
        ))
    }

    func testUnsortedDuplicatesCountCalendarDaysOnce() throws {
        let local = calendar("Asia/Shanghai")
        let early = date(2025, 6, 1, 9, in: local)
        let duplicate = date(2025, 6, 1, 22, in: local)
        let late = date(2025, 6, 3, in: local)
        let recap = try XCTUnwrap(AlbumDayRecap.make(
            dates: [late, duplicate, early], isOwner: true, calendar: local
        ))
        XCTAssertEqual(recap.dayCount, 2)
        XCTAssertEqual(recap.firstDay, local.startOfDay(for: early))
        XCTAssertEqual(recap.lastDay, local.startOfDay(for: late))
        let oneDay = try XCTUnwrap(AlbumDayRecap.make(
            dates: [duplicate, early], isOwner: true, calendar: local
        ))
        XCTAssertEqual(oneDay.dayCount, 1)
        XCTAssertEqual(oneDay.firstDay, oneDay.lastDay)
    }

    func testLocalTimezoneBoundaryAndDST() throws {
        let utc = calendar("Etc/UTC")
        let tokyo = calendar("Asia/Tokyo")
        let beforeUTCmidnight = date(2025, 1, 1, 23, 30, in: utc)
        let afterUTCmidnight = date(2025, 1, 2, 0, 30, in: utc)
        let tokyoRecap = try XCTUnwrap(AlbumDayRecap.make(
            dates: [beforeUTCmidnight, afterUTCmidnight],
            isOwner: true, calendar: tokyo
        ))
        XCTAssertEqual(tokyoRecap.dayCount, 1)
        XCTAssertEqual(tokyoRecap.firstDay, tokyo.startOfDay(for: afterUTCmidnight))

        let losAngeles = calendar("America/Los_Angeles")
        let beforeJump = date(2025, 3, 9, 1, 30, in: losAngeles)
        let afterJump = date(2025, 3, 9, 3, 30, in: losAngeles)
        let nextDay = date(2025, 3, 10, 0, 15, in: losAngeles)
        let dstRecap = try XCTUnwrap(AlbumDayRecap.make(
            dates: [nextDay, afterJump, beforeJump],
            isOwner: true, calendar: losAngeles
        ))
        XCTAssertEqual(dstRecap.dayCount, 2)
        XCTAssertEqual(dstRecap.firstDay, losAngeles.startOfDay(for: beforeJump))
        XCTAssertEqual(dstRecap.lastDay, losAngeles.startOfDay(for: nextDay))
    }

    func testRemovingExcludedEntryChangesOnlyCuratedResult() throws {
        let local = calendar("Asia/Shanghai")
        let excluded = date(2025, 6, 1, in: local)
        let included = [date(2025, 6, 2, in: local),
                        date(2025, 6, 3, in: local)]
        let all = try XCTUnwrap(AlbumDayRecap.make(
            dates: [excluded] + included, isOwner: true, calendar: local
        ))
        let curated = try XCTUnwrap(AlbumDayRecap.make(
            dates: included, isOwner: true, calendar: local
        ))
        XCTAssertEqual(all.dayCount, 3)
        XCTAssertEqual(curated.dayCount, 2)
        XCTAssertEqual(curated.firstDay, local.startOfDay(for: included[0]))
        XCTAssertEqual(curated.lastDay, local.startOfDay(for: included[1]))
    }
}
