import Foundation
import XCTest
@testable import Mettage

final class DailyTaskPerPetCacheTests: XCTestCase {
    private func makeTitle(_ key: String = "new_companion") -> DailyTaskTitleDto {
        DailyTaskTitleDto(
            key: key,
            zh: "初识伙伴",
            en: "New Companion",
            ja: "はじめまして",
            ko: "새로운 친구"
        )
    }

    private func makeTasks(
        dateKey: String = "2026-12-30",
        petId: UUID? = nil,
        totalEnergy: Int = 0,
        totalCareDays: Int = 0,
        items: [DailyTaskItemDto]? = nil
    ) -> DailyTasksTodayDto {
        let defaultItems = items ?? [
            DailyTaskItemDto(
                taskKey: "mood_checkin",
                energy: 15,
                completed: false,
                completedAt: nil
            ),
            DailyTaskItemDto(
                taskKey: "share_or_walk",
                energy: 25,
                completed: false,
                completedAt: nil
            ),
            DailyTaskItemDto(
                taskKey: "pet_interact",
                energy: 20,
                completed: false,
                completedAt: nil
            )
        ]
        return DailyTasksTodayDto(
            dateKey: dateKey,
            petId: petId?.uuidString.lowercased(),
            totalEnergy: totalEnergy,
            totalCareDays: totalCareDays,
            title: makeTitle(),
            nextTitleEnergy: 50,
            items: defaultItems
        )
    }

    private func makeShanghaiDate(
        year: Int = 2026,
        month: Int = 12,
        day: Int = 30,
        hour: Int = 12,
        minute: Int = 0,
        second: Int = 0
    ) throws -> (Date, Calendar) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        let date = try XCTUnwrap(
            calendar.date(
                from: DateComponents(
                    year: year,
                    month: month,
                    day: day,
                    hour: hour,
                    minute: minute,
                    second: second
                )
            )
        )
        return (date, calendar)
    }

    func testPerPetCacheIsolatesTwoPetsUnderSameAccount() throws {
        let (now, calendar) = try makeShanghaiDate()
        let userId = UUID()
        let petA = UUID()
        let petB = UUID()

        let scopeA = DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petA)
        let scopeB = DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petB)

        let tasksA = makeTasks(petId: petA, totalEnergy: 40, totalCareDays: 3)
        let tasksB = makeTasks(petId: petB, totalEnergy: 15, totalCareDays: 1)

        var cache = DailyTaskPerPetCache()
        let tokenA = cache.beginRequest(for: scopeA)
        XCTAssertTrue(cache.commitResponse(tasksA, for: tokenA, now: now))

        let tokenB = cache.beginRequest(for: scopeB)
        XCTAssertTrue(cache.commitResponse(tasksB, for: tokenB, now: now))

        XCTAssertEqual(cache.cached(for: scopeA, now: now, calendar: calendar)?.totalEnergy, 40)
        XCTAssertEqual(cache.cached(for: scopeA, now: now, calendar: calendar)?.petId, petA.uuidString.lowercased())
        XCTAssertEqual(cache.cached(for: scopeB, now: now, calendar: calendar)?.totalEnergy, 15)
        XCTAssertEqual(cache.cached(for: scopeB, now: now, calendar: calendar)?.petId, petB.uuidString.lowercased())
        XCTAssertEqual(cache.cachedScopeCount, 2)
    }

    func testSwitchingPetRejectsLateResponseFromPreviousPet() throws {
        let (now, calendar) = try makeShanghaiDate()
        let userId = UUID()
        let petA = UUID()
        let petB = UUID()

        let scopeA = DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petA)
        let scopeB = DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petB)

        var cache = DailyTaskPerPetCache()
        let staleTokenA = cache.beginRequest(for: scopeA)

        // User switches from Pet A -> Pet B before Pet A's response returns
        let currentTokenB = cache.beginRequest(for: scopeB)
        XCTAssertFalse(cache.isCurrent(staleTokenA))
        XCTAssertTrue(cache.isCurrent(currentTokenB))

        let tasksB = makeTasks(petId: petB, totalEnergy: 25, totalCareDays: 2)
        XCTAssertTrue(cache.commitResponse(tasksB, for: currentTokenB, now: now))

        // Late response from Pet A arrives after switching to Pet B
        let lateTasksA = makeTasks(petId: petA, totalEnergy: 99, totalCareDays: 9)
        XCTAssertFalse(
            cache.commitResponse(lateTasksA, for: staleTokenA, now: now),
            "Late response for Pet A must never commit after switching to Pet B"
        )

        XCTAssertEqual(cache.activeScope, scopeB)
        XCTAssertEqual(cache.cached(for: scopeB, now: now, calendar: calendar)?.totalEnergy, 25)
        XCTAssertNil(cache.cached(for: scopeA, now: now, calendar: calendar))
    }

    func testAccountSwitchAndSignOutClearPreviousAccountCache() throws {
        let (now, calendar) = try makeShanghaiDate()
        let user1 = UUID()
        let user2 = UUID()
        let pet1 = UUID()
        let pet2 = UUID()

        let scope1 = DailyTaskPerPetCache.ScopeKey(userId: user1, petId: pet1)
        let scope2 = DailyTaskPerPetCache.ScopeKey(userId: user2, petId: pet2)

        var cache = DailyTaskPerPetCache()
        let token1 = cache.beginRequest(for: scope1)
        XCTAssertTrue(cache.commitResponse(makeTasks(petId: pet1, totalEnergy: 60), for: token1, now: now))

        // Account switch: User 1 -> User 2
        let genAfterSwitch = cache.activateScope(scope2)
        XCTAssertGreaterThan(genAfterSwitch, token1.generation)
        XCTAssertNil(cache.cached(for: scope1, now: now, calendar: calendar))
        XCTAssertFalse(cache.commitResponse(makeTasks(petId: pet1, totalEnergy: 80), for: token1, now: now))

        // Store for User 2 then sign out
        let token2 = cache.beginRequest(for: scope2)
        XCTAssertTrue(cache.commitResponse(makeTasks(petId: pet2, totalEnergy: 15), for: token2, now: now))
        XCTAssertEqual(cache.cachedScopeCount, 1)

        cache.activateScope(nil)
        XCTAssertEqual(cache.cachedScopeCount, 0)
        XCTAssertNil(cache.activeScope)
        XCTAssertFalse(cache.isCurrent(token2))
    }

    func testLegacyAndV15JsonBackwardCompatibleDecoding() throws {
        let decoder = MettageJSON.makeDecoder()

        let legacyJSON = """
        {
          "dateKey": "2026-12-30",
          "totalEnergy": 15,
          "totalCareDays": 1,
          "title": {
            "key": "new_companion",
            "zh": "初识伙伴",
            "en": "New Companion",
            "ja": "はじめまして",
            "ko": "새로운 친구"
          },
          "nextTitleEnergy": 50,
          "items": [
            {
              "taskKey": "mood_checkin",
              "energy": 15,
              "completed": true,
              "completedAt": "2026-12-30T04:20:00.000Z"
            },
            {
              "taskKey": "share_or_walk",
              "energy": 25,
              "completed": false,
              "completedAt": null
            }
          ]
        }
        """.data(using: .utf8)!

        let legacy = try decoder.decode(DailyTasksTodayDto.self, from: legacyJSON)
        XCTAssertNil(legacy.petId)
        XCTAssertEqual(legacy.items.count, 2)
        XCTAssertEqual(legacy.items[0].status, "completed")
        XCTAssertTrue(legacy.items[0].completed)
        XCTAssertFalse(legacy.items[0].skipped)
        XCTAssertNil(legacy.items[0].skippedAt)
        XCTAssertEqual(legacy.items[1].status, "pending")
        XCTAssertFalse(legacy.items[1].completed)
        XCTAssertFalse(legacy.items[1].skipped)
        XCTAssertTrue(legacy.items[1].isPending)

        let v15JSON = """
        {
          "dateKey": "2026-12-30",
          "petId": "11111111-2222-3333-4444-555555555555",
          "totalEnergy": 40,
          "totalCareDays": 2,
          "title": {
            "key": "new_companion",
            "zh": "初识伙伴",
            "en": "New Companion",
            "ja": "はじめまして",
            "ko": "새로운 친구"
          },
          "nextTitleEnergy": 50,
          "items": [
            {
              "taskKey": "share_or_walk",
              "energy": 25,
              "status": "skipped",
              "completed": false,
              "completedAt": null,
              "skipped": true,
              "skippedAt": "2026-12-30T04:22:00.000Z"
            }
          ]
        }
        """.data(using: .utf8)!

        let v15 = try decoder.decode(DailyTasksTodayDto.self, from: v15JSON)
        XCTAssertEqual(v15.petId, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(v15.items[0].status, "skipped")
        XCTAssertFalse(v15.items[0].completed)
        XCTAssertTrue(v15.items[0].skipped)
        XCTAssertNotNil(v15.items[0].skippedAt)
        XCTAssertFalse(v15.items[0].isPending)

        let skipReq = SkipDailyTaskRequestDto(petId: "ABCDEF01-2345-6789-ABCD-EF0123456789")
        XCTAssertEqual(skipReq.petId, "abcdef01-2345-6789-abcd-ef0123456789")
        XCTAssertNil(SkipDailyTaskRequestDto(petId: "   ").petId)
    }

    func testLocalSkipThenCatchUpCompleteAwardsEnergyCleanly() throws {
        let (now, _) = try makeShanghaiDate()
        let petId = UUID()
        let initial = makeTasks(petId: petId, totalEnergy: 10, totalCareDays: 0)

        // Step 1: Skip share_or_walk -> +0 energy, +0 care days
        let skipped = DailyTaskPerPetCache.applyLocalSkip(to: initial, taskKey: "share_or_walk", now: now)
        let skippedItem = try XCTUnwrap(skipped.items.first(where: { $0.taskKey == "share_or_walk" }))
        XCTAssertEqual(skippedItem.status, "skipped")
        XCTAssertTrue(skippedItem.skipped)
        XCTAssertFalse(skippedItem.completed)
        XCTAssertEqual(skippedItem.skippedAt, now)
        XCTAssertEqual(skipped.totalEnergy, 10)
        XCTAssertEqual(skipped.totalCareDays, 0)

        // Idempotent second skip
        let skippedAgain = DailyTaskPerPetCache.applyLocalSkip(to: skipped, taskKey: "share_or_walk", now: now.addingTimeInterval(5))
        XCTAssertEqual(skippedAgain, skipped)

        // Step 2: Catch-up complete the skipped task -> +25 energy, care days 0 -> 1
        let later = now.addingTimeInterval(30)
        let caughtUp = DailyTaskPerPetCache.applyLocalComplete(to: skipped, taskKey: "share_or_walk", now: later)
        let completedItem = try XCTUnwrap(caughtUp.items.first(where: { $0.taskKey == "share_or_walk" }))
        XCTAssertEqual(completedItem.status, "completed")
        XCTAssertTrue(completedItem.completed)
        XCTAssertFalse(completedItem.skipped)
        XCTAssertNil(completedItem.skippedAt)
        XCTAssertEqual(completedItem.completedAt, later)
        XCTAssertEqual(caughtUp.totalEnergy, 35)
        XCTAssertEqual(caughtUp.totalCareDays, 1)

        // Step 3: Complete a second task same day -> +15 energy, care days remains 1
        let secondDone = DailyTaskPerPetCache.applyLocalComplete(to: caughtUp, taskKey: "mood_checkin", now: later)
        XCTAssertEqual(secondDone.totalEnergy, 50)
        XCTAssertEqual(secondDone.totalCareDays, 1)
    }

    func testCompletedTaskIsNeverDowngradedBySkipOrDoubleAwarded() throws {
        let (now, _) = try makeShanghaiDate()
        let petId = UUID()
        let initial = makeTasks(petId: petId, totalEnergy: 0, totalCareDays: 0)

        let completed = DailyTaskPerPetCache.applyLocalComplete(to: initial, taskKey: "mood_checkin", now: now)
        XCTAssertEqual(completed.totalEnergy, 15)
        XCTAssertEqual(completed.totalCareDays, 1)

        // Attempting to skip an already completed task must leave it completed with energy intact
        let afterSkip = DailyTaskPerPetCache.applyLocalSkip(to: completed, taskKey: "mood_checkin", now: now.addingTimeInterval(10))
        let item = try XCTUnwrap(afterSkip.items.first(where: { $0.taskKey == "mood_checkin" }))
        XCTAssertEqual(item.status, "completed")
        XCTAssertTrue(item.completed)
        XCTAssertFalse(item.skipped)
        XCTAssertNil(item.skippedAt)
        XCTAssertEqual(afterSkip.totalEnergy, 15)
        XCTAssertEqual(afterSkip.totalCareDays, 1)

        // Completing again is idempotent (no double energy)
        let afterSecondComplete = DailyTaskPerPetCache.applyLocalComplete(to: completed, taskKey: "mood_checkin", now: now.addingTimeInterval(20))
        XCTAssertEqual(afterSecondComplete, completed)
    }

    func testLocalMutationsInCacheInstanceStayIsolatedPerPet() throws {
        let (now, calendar) = try makeShanghaiDate()
        let userId = UUID()
        let petA = UUID()
        let petB = UUID()
        let scopeA = DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petA)
        let scopeB = DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petB)

        var cache = DailyTaskPerPetCache()
        cache.store(makeTasks(petId: petA), for: scopeA, now: now)
        cache.store(makeTasks(petId: petB), for: scopeB, now: now)

        cache.applyLocalComplete(taskKey: "mood_checkin", for: scopeA, now: now)
        cache.applyLocalSkip(taskKey: "share_or_walk", for: scopeB, now: now)

        let cachedA = try XCTUnwrap(cache.cached(for: scopeA, now: now, calendar: calendar))
        let cachedB = try XCTUnwrap(cache.cached(for: scopeB, now: now, calendar: calendar))

        XCTAssertEqual(cachedA.totalEnergy, 15)
        XCTAssertTrue(cachedA.items.first(where: { $0.taskKey == "mood_checkin" })?.completed == true)
        XCTAssertFalse(cachedA.items.first(where: { $0.taskKey == "share_or_walk" })?.skipped == true)

        XCTAssertEqual(cachedB.totalEnergy, 0)
        XCTAssertFalse(cachedB.items.first(where: { $0.taskKey == "mood_checkin" })?.completed == true)
        XCTAssertTrue(cachedB.items.first(where: { $0.taskKey == "share_or_walk" })?.skipped == true)
    }

    func testCacheExpiresAfterTTLAndAcrossMidnight() throws {
        let (beforeMidnight, calendar) = try makeShanghaiDate(
            year: 2026, month: 12, day: 30, hour: 23, minute: 59, second: 45
        )
        let sameDayFresh = beforeMidnight.addingTimeInterval(10) // 23:59:55
        let nextDayWithinTTL = beforeMidnight.addingTimeInterval(20) // 00:00:05 next day

        let scope = DailyTaskPerPetCache.ScopeKey(userId: UUID(), petId: UUID())
        var cache = DailyTaskPerPetCache()
        cache.store(makeTasks(dateKey: "2026-12-30", petId: scope.petId, totalEnergy: 20), for: scope, now: beforeMidnight)

        XCTAssertNotNil(cache.cached(for: scope, now: sameDayFresh, calendar: calendar, ttl: 60))
        XCTAssertNil(cache.cachedPruningExpired(for: scope, now: nextDayWithinTTL, calendar: calendar, ttl: 60))
        XCTAssertEqual(cache.cachedScopeCount, 0)
    }
}
