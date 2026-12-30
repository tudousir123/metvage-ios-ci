import XCTest
@testable import Mettage

final class RefreshAllGateTests: XCTestCase {
    private actor RefreshCounter {
        private(set) var count = 0
        func increment() { count += 1 }
    }

    private enum Failure: Error { case expected, timedOut }

    private static func waitForCount(_ count: Int, on gate: RefreshAllGate) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while await gate.waitingCount != count {
            guard ContinuousClock.now < deadline else { throw Failure.timedOut }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
    }

    func testOverlappingRunsShareWorkAndLaterRunStartsAgain() async throws {
        let gate = RefreshAllGate()
        let counter = RefreshCounter()
        let (stream, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        let started = expectation(description: "first work started")

        let first = Task {
            await gate.run {
                await counter.increment()
                started.fulfill()
                for await _ in stream { break }
            }
        }
        await fulfillment(of: [started], timeout: 3)

        let second = Task {
            await gate.run { await counter.increment() }
        }
        try await Self.waitForCount(1, on: gate)
        release.finish()
        await first.value
        await second.value
        let afterOverlap = await counter.count
        XCTAssertEqual(afterOverlap, 1)

        await gate.run { await counter.increment() }
        let afterLater = await counter.count
        XCTAssertEqual(afterLater, 2)
    }

    func testThrowDoesNotBlockLaterRun() async {
        let gate = RefreshAllGate()
        let counter = RefreshCounter()
        do {
            try await gate.run { () async throws -> Void in
                throw Failure.expected
            }
            XCTFail("Expected failure")
        } catch Failure.expected {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        await gate.run { await counter.increment() }
        let afterThrow = await counter.count
        XCTAssertEqual(afterThrow, 1)
    }

    func testOwnerCancelDoesNotCancelSharedWaiter() async throws {
        let gate = RefreshAllGate()
        let counter = RefreshCounter()
        let (stream, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        let started = expectation(description: "shared work started")

        let owner = Task {
            await gate.run {
                await counter.increment()
                started.fulfill()
                for await _ in stream { break }
                await counter.increment()
            }
        }
        await fulfillment(of: [started], timeout: 3)

        let waiter = Task {
            await gate.run { await counter.increment() }
        }
        try await Self.waitForCount(1, on: gate)
        owner.cancel()
        release.finish()
        await waiter.value
        _ = await owner.result
        let afterShared = await counter.count
        XCTAssertEqual(afterShared, 2)

        await gate.run { await counter.increment() }
        let afterLater = await counter.count
        XCTAssertEqual(afterLater, 3)
    }
}
