import XCTest
@testable import Mettage

final class AlbumMilestoneFilterTests: XCTestCase {
    private func makeCalendar(_ tzId: String = "Asia/Shanghai") -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tzId)!
        return cal
    }

    private func date(
        _ year: Int, _ month: Int, _ day: Int,
        _ hour: Int = 12, _ minute: Int = 0,
        in cal: Calendar
    ) -> Date {
        cal.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        ))!
    }

    private func candidate(
        id: UUID = UUID(),
        createdAt: Date,
        content: String = "",
        locationTag: String = "",
        visibility: String = "public"
    ) -> AlbumMilestoneFilter.Candidate {
        AlbumMilestoneFilter.Candidate(
            id: id,
            createdAt: createdAt,
            content: content,
            locationTag: locationTag,
            visibilityRawValue: visibility
        )
    }

    func testAllFilterPreservesOriginalOrderAndVisibility() {
        let cal = makeCalendar()
        let p1 = candidate(createdAt: date(2026, 5, 1, in: cal), content: "A", visibility: "private")
        let p2 = candidate(createdAt: date(2026, 3, 1, in: cal), content: "B", visibility: "public")
        let p3 = candidate(createdAt: date(2026, 8, 1, in: cal), content: "C", visibility: "private")

        let result = AlbumMilestoneFilter.all.filter([p1, p2, p3], calendar: cal)
        XCTAssertEqual(result.map(\.id), [p1.id, p2.id, p3.id])
        XCTAssertEqual(result.map(\.visibilityRawValue), ["private", "public", "private"])
    }

    func testBirthdayFilterMatchesWindowIncludingYearBoundaryAndKeywords() {
        let cal = makeCalendar()
        let birthday = date(2023, 12, 31, in: cal)

        let windowBefore = candidate(createdAt: date(2025, 12, 28, in: cal), content: "日常玩耍", visibility: "private")
        let windowWrapAfter = candidate(createdAt: date(2026, 1, 2, in: cal), content: "新年晒太阳", visibility: "public")
        let outsideWindow = candidate(createdAt: date(2026, 1, 6, in: cal), content: "普通散步")
        let keywordMatch = candidate(createdAt: date(2026, 6, 10, in: cal), content: "提前吃三文鱼生日蛋糕！")

        let result = AlbumMilestoneFilter.birthday.filter(
            [windowBefore, windowWrapAfter, outsideWindow, keywordMatch],
            petBirthday: birthday,
            calendar: cal
        )

        XCTAssertEqual(result.map(\.id), [windowBefore.id, windowWrapAfter.id, keywordMatch.id])
        XCTAssertEqual(result[0].visibilityRawValue, "private")
        XCTAssertEqual(result[1].visibilityRawValue, "public")
    }

    func testGotchaDayMatchesKeywordsFirstMonthAndEarliestFallback() {
        let cal = makeCalendar()
        let petCreatedAt = date(2025, 3, 1, in: cal)

        let firstWeek = candidate(createdAt: date(2025, 3, 10, in: cal), content: "新窝很软", visibility: "private")
        let ordinaryLater = candidate(createdAt: date(2025, 8, 15, in: cal), content: "午睡中")
        let anniversaryKeyword = candidate(createdAt: date(2026, 3, 1, in: cal), content: "到家一周年纪念！")

        let withAnchor = AlbumMilestoneFilter.gotchaDay.filter(
            [ordinaryLater, anniversaryKeyword, firstWeek],
            petCreatedAt: petCreatedAt,
            calendar: cal
        )
        // Preserves input order: anniversaryKeyword then firstWeek
        XCTAssertEqual(withAnchor.map(\.id), [anniversaryKeyword.id, firstWeek.id])
        XCTAssertEqual(withAnchor[1].visibilityRawValue, "private")

        // Without petCreatedAt, earliest record still matches as onboarding record
        let earliest = candidate(createdAt: date(2025, 1, 1, in: cal), content: "建档第一条")
        let later = candidate(createdAt: date(2025, 9, 1, in: cal), content: "日常晒太阳")
        let withoutAnchor = AlbumMilestoneFilter.gotchaDay.filter(
            [later, earliest],
            petCreatedAt: nil,
            calendar: cal
        )
        XCTAssertEqual(withoutAnchor.map(\.id), [earliest.id])
    }

    func testFirstOutingMatchesLocationTagAndOutingKeywords() {
        let cal = makeCalendar()
        let withLocation = candidate(
            createdAt: date(2026, 4, 1, in: cal),
            content: "开心！",
            locationTag: "朝阳公园",
            visibility: "public"
        )
        let withKeyword = candidate(
            createdAt: date(2026, 4, 10, in: cal),
            content: "周末海边露营",
            locationTag: "",
            visibility: "private"
        )
        let indoorNap = candidate(
            createdAt: date(2026, 4, 12, in: cal),
            content: "窝在沙发上睡觉",
            locationTag: "   "
        )

        let result = AlbumMilestoneFilter.firstOuting.filter(
            [withLocation, indoorNap, withKeyword],
            calendar: cal
        )
        XCTAssertEqual(result.map(\.id), [withLocation.id, withKeyword.id])
        XCTAssertEqual(result.map(\.visibilityRawValue), ["public", "private"])
    }

    func testEmptyInputAndNoMatchesReturnEmptySafely() {
        let cal = makeCalendar()
        let plain = candidate(createdAt: date(2026, 7, 15, in: cal), content: "居家打盹")

        for filter in AlbumMilestoneFilter.allCases {
            XCTAssertTrue(filter.filter([], calendar: cal).isEmpty)
        }
        XCTAssertTrue(
            AlbumMilestoneFilter.birthday.filter([plain], petBirthday: date(2024, 1, 1, in: cal), calendar: cal).isEmpty
        )
        XCTAssertTrue(
            AlbumMilestoneFilter.gotchaDay.filter([plain], petCreatedAt: date(2024, 1, 1, in: cal), calendar: cal).isEmpty
        )
        XCTAssertTrue(
            AlbumMilestoneFilter.firstOuting.filter([plain], calendar: cal).isEmpty
        )
    }
}
