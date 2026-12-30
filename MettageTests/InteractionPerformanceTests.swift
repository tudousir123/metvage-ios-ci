import XCTest
import Observation
import SwiftData
@testable import Mettage

final class InteractionPerformanceTests: XCTestCase {
    private final class Flag: @unchecked Sendable {
        var value: Bool = false
    }

    private actor ConcurrencyTracker {
        private(set) var active: Int = 0
        private(set) var maxObserved: Int = 0

        func enter() {
            active += 1
            if active > maxObserved {
                maxObserved = active
            }
        }

        func leave() {
            active -= 1
        }
    }

    // MARK: - 1. @ObservationIgnored Haptic Counters

    @MainActor
    func testHapticCountersDoNotTriggerObservationTracking() {
        let session = AppSession()
        let hapticChanged = Flag()

        withObservationTracking {
            _ = session.hapticSelectionCount
            _ = session.hapticSuccessCount
        } onChange: {
            hapticChanged.value = true
        }

        let initialSelection = session.hapticSelectionCount
        let initialSuccess = session.hapticSuccessCount

        session.hapticSelectionCount &+= 1
        session.hapticSuccessCount &+= 1

        XCTAssertEqual(session.hapticSelectionCount, initialSelection + 1)
        XCTAssertEqual(session.hapticSuccessCount, initialSuccess + 1)
        XCTAssertFalse(
            hapticChanged.value,
            "Incrementing @ObservationIgnored haptic counters must not invalidate @Observable observers"
        )

        // Positive control: tracked properties on AppSession still trigger withObservationTracking.
        let dataVersionChanged = Flag()
        withObservationTracking {
            _ = session.dataVersion
        } onChange: {
            dataVersionChanged.value = true
        }

        session.notifyDataChanged()
        XCTAssertTrue(dataVersionChanged.value, "Expected tracked dataVersion change to fire onChange")
    }

    // MARK: - 2. Domain Version Counters

    @MainActor
    func testDomainVersionCountersIncrementAndTrackIndependently() {
        let session = AppSession()

        let initialPosts = session.postsVersion
        let initialPets = session.petsVersion
        let initialLikes = session.likesVersion
        let initialDailyTasks = session.dailyTasksVersion

        // Mutating postsVersion notifies posts observers only.
        let postsTriggered = Flag()
        let petsTriggered = Flag()
        let likesTriggered = Flag()
        let dailyTasksTriggered = Flag()

        withObservationTracking { _ = session.postsVersion } onChange: { postsTriggered.value = true }
        withObservationTracking { _ = session.petsVersion } onChange: { petsTriggered.value = true }
        withObservationTracking { _ = session.likesVersion } onChange: { likesTriggered.value = true }
        withObservationTracking { _ = session.dailyTasksVersion } onChange: { dailyTasksTriggered.value = true }

        session.postsVersion &+= 1
        XCTAssertEqual(session.postsVersion, initialPosts + 1)
        XCTAssertTrue(postsTriggered.value)
        XCTAssertFalse(petsTriggered.value)
        XCTAssertFalse(likesTriggered.value)
        XCTAssertFalse(dailyTasksTriggered.value)

        // Mutating petsVersion notifies pets observers only.
        session.petsVersion &+= 1
        XCTAssertEqual(session.petsVersion, initialPets + 1)
        XCTAssertTrue(petsTriggered.value)
        XCTAssertFalse(likesTriggered.value)
        XCTAssertFalse(dailyTasksTriggered.value)

        // Mutating likesVersion notifies likes observers only.
        session.likesVersion &+= 1
        XCTAssertEqual(session.likesVersion, initialLikes + 1)
        XCTAssertTrue(likesTriggered.value)
        XCTAssertFalse(dailyTasksTriggered.value)

        // Mutating dailyTasksVersion notifies dailyTasks observers.
        session.dailyTasksVersion &+= 1
        XCTAssertEqual(session.dailyTasksVersion, initialDailyTasks + 1)
        XCTAssertTrue(dailyTasksTriggered.value)
    }

    // MARK: - 3. Bounded Concurrency & Order Preservation

    func testRunBoundedConcurrentPreservesInputOrderWithInvertedDelays() async throws {
        let items = Array(0..<8)
        let results = try await RemoteAPIRepository.runBoundedConcurrent(
            maxConcurrent: 3,
            items: items
        ) { value in
            // Earlier items sleep longer so completions arrive out of order.
            let delayMs = UInt64((items.count - value) * 8)
            try await Task.sleep(nanoseconds: delayMs * 1_000_000)
            return "item-\(value)"
        }

        XCTAssertEqual(results, items.map { "item-\($0)" })
    }

    func testRunBoundedConcurrentEnforcesMaxConcurrencyLimit() async throws {
        let tracker = ConcurrencyTracker()
        let items = Array(0..<9)
        let maxLimit = 3

        let results = try await RemoteAPIRepository.runBoundedConcurrent(
            maxConcurrent: maxLimit,
            items: items
        ) { value in
            await tracker.enter()
            try await Task.sleep(nanoseconds: 25_000_000)
            await tracker.leave()
            return value * 2
        }

        let maxObserved = await tracker.maxObserved
        XCTAssertEqual(results, items.map { $0 * 2 })
        XCTAssertLessThanOrEqual(maxObserved, maxLimit, "Active tasks must not exceed maxConcurrent")
        XCTAssertGreaterThanOrEqual(maxObserved, 2, "Work should actually execute concurrently")
    }

    func testRunBoundedConcurrentHandlesEmptyAndInvalidLimitAndErrors() async throws {
        let emptyResult: [Int] = try await RemoteAPIRepository.runBoundedConcurrent(
            maxConcurrent: 3,
            items: [Int]()
        ) { $0 }
        XCTAssertTrue(emptyResult.isEmpty)

        // maxConcurrent <= 0 clamps safely to 1 and still preserves order.
        let clampedResult = try await RemoteAPIRepository.runBoundedConcurrent(
            maxConcurrent: 0,
            items: [10, 20, 30]
        ) { $0 + 1 }
        XCTAssertEqual(clampedResult, [11, 21, 31])

        // Error propagation
        enum SampleError: Error, Equatable {
            case failedAt(Int)
        }
        do {
            _ = try await RemoteAPIRepository.runBoundedConcurrent(
                maxConcurrent: 2,
                items: [1, 2, 3, 4]
            ) { value in
                if value == 2 {
                    throw SampleError.failedAt(value)
                }
                try await Task.sleep(nanoseconds: 10_000_000)
                return value
            }
            XCTFail("Expected SampleError.failedAt(2) to be thrown")
        } catch let error as SampleError {
            XCTAssertEqual(error, .failedAt(2))
        }
    }

    // MARK: - 4. Repository User Profile Freshness Deduplication

    @MainActor
    func testShouldSkipUserProfileFetchRespectsExplicitFlagAndTTL() throws {
        let schema = Schema([UserAccount.self, Pet.self, Post.self, Comment.self, LikeRelation.self, FollowRelation.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let api = APIClient(baseURL: URL(string: "http://127.0.0.1/api/v1")!)
        let repo = RemoteAPIRepository(context: container.mainContext, api: api, session: nil)

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertFalse(repo.shouldSkipUserProfileFetch(explicitSkip: false, now: t0))
        XCTAssertTrue(repo.shouldSkipUserProfileFetch(explicitSkip: true, now: t0))

        repo.markUserProfileFresh(at: t0)
        XCTAssertTrue(
            repo.shouldSkipUserProfileFetch(explicitSkip: false, now: t0.addingTimeInterval(5)),
            "Fresh profile fetched right after /auth/me or login should skip redundant GET /users/me"
        )
        XCTAssertFalse(
            repo.shouldSkipUserProfileFetch(
                explicitSkip: false,
                now: t0.addingTimeInterval(RemoteAPIRepository.freshUserProfileTTL + 1)
            ),
            "Expired profile freshness window should allow GET /users/me again"
        )

        repo.clearUserProfileFreshness()
        XCTAssertFalse(repo.shouldSkipUserProfileFetch(explicitSkip: false, now: t0.addingTimeInterval(1)))
    }
}
