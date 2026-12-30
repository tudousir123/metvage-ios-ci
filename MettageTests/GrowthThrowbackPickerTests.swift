import XCTest
@testable import Mettage

final class GrowthThrowbackPickerTests: XCTestCase {
    private let ownerA = UUID()
    private let ownerB = UUID()
    private let petA = UUID()
    private let petB = UUID()

    private func makeCalendar(_ tzId: String = "Asia/Shanghai") -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tzId)!
        return cal
    }

    private func date(
        _ year: Int, _ month: Int, _ day: Int,
        _ hour: Int = 10, _ minute: Int = 0,
        in cal: Calendar
    ) -> Date {
        cal.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        ))!
    }

    private func candidate(
        id: UUID = UUID(),
        authorUserId: UUID? = nil,
        linkedPetIds: [UUID]? = nil,
        visibility: String = "public",
        createdAt: Date,
        content: String = "memory",
        photoCount: Int = 1
    ) -> GrowthThrowbackPicker.Candidate {
        GrowthThrowbackPicker.Candidate(
            id: id,
            authorUserId: authorUserId ?? ownerA,
            linkedPetIds: linkedPetIds ?? [petA],
            visibilityRawValue: visibility,
            createdAt: createdAt,
            content: content,
            photoCount: photoCount
        )
    }

    func testPriorityOrderSameDayYearsAgoBeatsMonthsAgoAndEarlier() throws {
        let cal = makeCalendar()
        let now = date(2026, 12, 30, 15, 0, in: cal)

        let oneYearAgo = candidate(
            createdAt: date(2025, 12, 30, 9, 0, in: cal),
            content: "去年今日"
        )
        let threeMonthsAgo = candidate(
            createdAt: date(2026, 9, 30, 11, 0, in: cal),
            content: "三个月前今日"
        )
        let twentyDaysAgo = candidate(
            createdAt: date(2026, 12, 10, 8, 0, in: cal),
            content: "二十天前"
        )

        let picked = try XCTUnwrap(GrowthThrowbackPicker.pick(
            from: [twentyDaysAgo, threeMonthsAgo, oneYearAgo],
            ownerUserId: ownerA,
            petId: petA,
            now: now,
            calendar: cal
        ))
        XCTAssertEqual(picked.postId, oneYearAgo.id)
        XCTAssertEqual(picked.reason, .sameDayYearsAgo(1))
    }

    func testMonthsAgoPriorityBeatsEarlierMemory() throws {
        let cal = makeCalendar()
        let now = date(2026, 12, 30, 15, 0, in: cal)

        let threeMonthsAgo = candidate(
            createdAt: date(2026, 9, 30, 11, 0, in: cal),
            content: "满三个月纪念"
        )
        let twentyDaysAgo = candidate(
            createdAt: date(2026, 12, 10, 8, 0, in: cal),
            content: "二十天前"
        )

        let picked = try XCTUnwrap(GrowthThrowbackPicker.pick(
            from: [twentyDaysAgo, threeMonthsAgo],
            ownerUserId: ownerA,
            petId: petA,
            now: now,
            calendar: cal
        ))
        XCTAssertEqual(picked.postId, threeMonthsAgo.id)
        XCTAssertEqual(picked.reason, .monthsAgo(3))
    }

    func testEarlierMemoryDeterministicWithinSameDayAndPrefersPhotos() throws {
        let cal = makeCalendar()
        let nowMorning = date(2026, 12, 30, 8, 0, in: cal)
        let nowEvening = date(2026, 12, 30, 22, 30, in: cal)

        let textOnly = candidate(
            createdAt: date(2026, 11, 10, in: cal),
            content: "纯文字往事",
            photoCount: 0
        )
        let photo1 = candidate(
            createdAt: date(2026, 11, 15, in: cal),
            content: "带图往事 1",
            photoCount: 2
        )
        let photo2 = candidate(
            createdAt: date(2026, 12, 1, in: cal),
            content: "带图往事 2",
            photoCount: 1
        )
        let all = [textOnly, photo1, photo2]

        let pick1 = try XCTUnwrap(GrowthThrowbackPicker.pick(
            from: all,
            ownerUserId: ownerA,
            petId: petA,
            now: nowMorning,
            calendar: cal
        ))
        let pick2 = try XCTUnwrap(GrowthThrowbackPicker.pick(
            from: all.reversed(),
            ownerUserId: ownerA,
            petId: petA,
            now: nowEvening,
            calendar: cal
        ))

        XCTAssertEqual(pick1.postId, pick2.postId)
        XCTAssertNotEqual(pick1.postId, textOnly.id)
        if case .earlierMemory(let days) = pick1.reason {
            XCTAssertGreaterThanOrEqual(days, 7)
        } else {
            XCTFail("Expected .earlierMemory reason, got \(pick1.reason)")
        }
    }

    func testTodayAndRecentPostsUnderSevenDaysAreNotPickedAndEmptyReturnsNil() {
        let cal = makeCalendar()
        let now = date(2026, 12, 30, 18, 0, in: cal)

        let todayPost = candidate(createdAt: date(2026, 12, 30, 9, 0, in: cal), content: "今天刚发")
        let yesterdayPost = candidate(createdAt: date(2026, 12, 29, 12, 0, in: cal), content: "昨天发的")
        let sixDaysAgoPost = candidate(createdAt: date(2026, 12, 24, 12, 0, in: cal), content: "6天前")

        XCTAssertNil(GrowthThrowbackPicker.pick(
            from: [],
            ownerUserId: ownerA,
            petId: petA,
            now: now,
            calendar: cal
        ))
        XCTAssertNil(GrowthThrowbackPicker.pick(
            from: [todayPost, yesterdayPost, sixDaysAgoPost],
            ownerUserId: ownerA,
            petId: petA,
            now: now,
            calendar: cal
        ))
    }

    func testPreservesPrivateVisibilityAndIsolatesOwnerAndPet() throws {
        let cal = makeCalendar()
        let now = date(2026, 12, 30, 12, 0, in: cal)

        let otherOwnerPost = candidate(
            authorUserId: ownerB,
            linkedPetIds: [petA],
            visibility: "public",
            createdAt: date(2025, 12, 30, in: cal),
            content: "别人发的同日帖"
        )
        let otherPetPost = candidate(
            authorUserId: ownerA,
            linkedPetIds: [petB],
            visibility: "public",
            createdAt: date(2025, 12, 30, in: cal),
            content: "另一只宠物的同日帖"
        )
        let myPrivatePost = candidate(
            authorUserId: ownerA,
            linkedPetIds: [petA],
            visibility: "private",
            createdAt: date(2026, 12, 1, in: cal),
            content: "仅自己可见的日记"
        )

        let picked = try XCTUnwrap(GrowthThrowbackPicker.pick(
            from: [otherOwnerPost, otherPetPost, myPrivatePost],
            ownerUserId: ownerA,
            petId: petA,
            now: now,
            calendar: cal
        ))
        XCTAssertEqual(picked.postId, myPrivatePost.id)
        XCTAssertEqual(picked.visibilityRawValue, "private")
    }

    func testSkipTodayRecoversTomorrowAndScopedIsolationWorks() throws {
        let cal = makeCalendar()
        let today = date(2026, 12, 30, 14, 0, in: cal)
        let tomorrow = date(2026, 12, 31, 9, 0, in: cal)

        let postA = candidate(linkedPetIds: [petA], createdAt: date(2026, 11, 1, in: cal))
        let postB = candidate(linkedPetIds: [petB], createdAt: date(2026, 11, 1, in: cal))

        let suiteName = "mettage.test.throwback.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var store = GrowthThrowbackStore(defaults: defaults)
        store.skipToday(ownerUserId: ownerA, petId: petA, now: today, calendar: cal)

        // Pet A is skipped today
        XCTAssertEqual(
            GrowthThrowbackPicker.evaluate(
                from: [postA, postB],
                ownerUserId: ownerA,
                petId: petA,
                now: today,
                calendar: cal,
                skippedDateKeysByScope: store.skippedDateKeysByScope,
                excludedPostIdsByScope: store.excludedPostIdsByScope
            ),
            .skippedToday
        )
        XCTAssertNil(GrowthThrowbackPicker.pick(
            from: [postA, postB],
            ownerUserId: ownerA,
            petId: petA,
            now: today,
            calendar: cal,
            skippedDateKeysByScope: store.skippedDateKeysByScope,
            excludedPostIdsByScope: store.excludedPostIdsByScope
        ))

        // Pet B under same owner is NOT affected
        let petBPick = try XCTUnwrap(GrowthThrowbackPicker.pick(
            from: [postA, postB],
            ownerUserId: ownerA,
            petId: petB,
            now: today,
            calendar: cal,
            skippedDateKeysByScope: store.skippedDateKeysByScope,
            excludedPostIdsByScope: store.excludedPostIdsByScope
        ))
        XCTAssertEqual(petBPick.postId, postB.id)

        // Tomorrow Pet A automatically recovers
        let tomorrowPick = try XCTUnwrap(GrowthThrowbackPicker.pick(
            from: [postA],
            ownerUserId: ownerA,
            petId: petA,
            now: tomorrow,
            calendar: cal,
            skippedDateKeysByScope: store.skippedDateKeysByScope,
            excludedPostIdsByScope: store.excludedPostIdsByScope
        ))
        XCTAssertEqual(tomorrowPick.postId, postA.id)

        // Account switch resets all in-memory state cleanly
        store.resetForAccountChange()
        XCTAssertTrue(store.skippedDateKeysByScope.isEmpty)
        XCTAssertTrue(store.excludedPostIdsByScope.isEmpty)
    }

    func testPermanentExcludeFallsThroughToNextCandidateThenEmpty() throws {
        let cal = makeCalendar()
        let now = date(2026, 12, 30, 12, 0, in: cal)

        let first = candidate(createdAt: date(2025, 12, 30, in: cal), content: "去年今天")
        let second = candidate(createdAt: date(2026, 12, 1, in: cal), content: "29天前")

        var store = GrowthThrowbackStore(defaults: nil)

        let initial = try XCTUnwrap(GrowthThrowbackPicker.pick(
            from: [first, second],
            ownerUserId: ownerA,
            petId: petA,
            now: now,
            calendar: cal,
            skippedDateKeysByScope: store.skippedDateKeysByScope,
            excludedPostIdsByScope: store.excludedPostIdsByScope
        ))
        XCTAssertEqual(initial.postId, first.id)

        // Exclude first -> automatically selects second
        store.excludePost(first.id, ownerUserId: ownerA, petId: petA)
        let next = try XCTUnwrap(GrowthThrowbackPicker.pick(
            from: [first, second],
            ownerUserId: ownerA,
            petId: petA,
            now: now,
            calendar: cal,
            skippedDateKeysByScope: store.skippedDateKeysByScope,
            excludedPostIdsByScope: store.excludedPostIdsByScope
        ))
        XCTAssertEqual(next.postId, second.id)

        // Exclude second -> returns nil / empty (never fabricates)
        store.excludePost(second.id, ownerUserId: ownerA, petId: petA)
        XCTAssertEqual(
            GrowthThrowbackPicker.evaluate(
                from: [first, second],
                ownerUserId: ownerA,
                petId: petA,
                now: now,
                calendar: cal,
                skippedDateKeysByScope: store.skippedDateKeysByScope,
                excludedPostIdsByScope: store.excludedPostIdsByScope
            ),
            .empty
        )
    }
}
