import XCTest
@testable import Mettage

final class VideoTranscodeGateTests: XCTestCase {
    private actor Probe {
        private var active = 0
        private(set) var peak = 0
        private(set) var finished = 0

        func work() async throws {
            active += 1
            peak = max(peak, active)
            defer { active -= 1 }
            try await Task.sleep(nanoseconds: 10_000_000)
            finished += 1
        }
    }

    func testOverlappingRequestsRunOneAtATime() async throws {
        let gate = VideoTranscodeGate()
        let probe = Probe()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<12 {
                group.addTask { try await gate.run { try await probe.work() } }
            }
            try await group.waitForAll()
        }
        let peak = await probe.peak
        let completed = await probe.finished
        XCTAssertEqual(peak, 1)
        XCTAssertEqual(completed, 12)
    }

    private actor Order {
        private(set) var values: [Int] = []
        func add(_ id: Int) { values.append(id) }
    }

    private enum Failure: Error { case transcode, timedOut }

    private static func waitForCount(_ count: Int, on gate: VideoTranscodeGate) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while await gate.waitingCount != count {
            guard ContinuousClock.now < deadline else { throw Failure.timedOut }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
    }

    func testQueuedCancellationSkipsJobAndKeepsFIFO() async throws {
        let gate = VideoTranscodeGate()
        let order = Order()
        let (stream, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        let started = expectation(description: "owner started")
        let owner = Task {
            try await gate.run {
                started.fulfill()
                for await _ in stream { break }
            }
        }
        await fulfillment(of: [started], timeout: 3)
        let first = Task { try await gate.run { await order.add(1) } }
        try await Self.waitForCount(1, on: gate)
        let cancelled = Task { try await gate.run { await order.add(2) } }
        try await Self.waitForCount(2, on: gate)
        let last = Task { try await gate.run { await order.add(3) } }
        try await Self.waitForCount(3, on: gate)
        cancelled.cancel()
        try await Self.waitForCount(2, on: gate)
        do {
            try await cancelled.value
            XCTFail("Cancelled job completed normally")
        } catch is CancellationError { }
        let beforeRelease = await order.values
        XCTAssertTrue(beforeRelease.isEmpty)
        release.finish()
        try await owner.value
        try await first.value
        try await last.value
        let result = await order.values
        XCTAssertEqual(result, [1, 3])
    }

    func testErrorIsPropagatedAndPermitReleased() async throws {
        let gate = VideoTranscodeGate()
        do {
            try await gate.run { throw Failure.transcode }
            XCTFail("Expected transcode failure")
        } catch Failure.transcode { }
        let probe = Probe()
        try await gate.run { try await probe.work() }
        let completed = await probe.finished
        XCTAssertEqual(completed, 1)
    }

    func testCancelledOwnerKeepsPermitUntilCleanupFinishes() async throws {
        let gate = VideoTranscodeGate()
        let order = Order()
        let (stream, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        // Cleanup is unstructured: cancelling the parent must not close its permit early.
        let cleanup = Task { for await _ in stream { break } }
        let started = expectation(description: "cleanup pending")
        let owner = Task {
            try await gate.run {
                started.fulfill()
                await cleanup.value
                await order.add(1)
                try Task.checkCancellation()
            }
        }
        await fulfillment(of: [started], timeout: 3)
        owner.cancel()
        let next = Task { try await gate.run { await order.add(2) } }
        try await Self.waitForCount(1, on: gate)
        release.finish()
        do {
            try await owner.value
            XCTFail("Expected cancellation")
        } catch is CancellationError { }
        try await next.value
        let result = await order.values
        XCTAssertEqual(result, [1, 2])
    }

    func testAlreadyCancelledCallerNeverStarts() async throws {
        let gate = VideoTranscodeGate()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await gate.run { XCTFail("Started cancelled work") }
        }
        do {
            try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError { }
        try await gate.run { try Task.checkCancellation() }
    }
}
