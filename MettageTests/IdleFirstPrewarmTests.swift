import Foundation
import XCTest
@testable import Mettage

private actor HeldPrepares {
    private var pending: [String: CheckedContinuation<String?, Error>] = [:]
    private let started: AsyncStream<String>.Continuation

    init(started: AsyncStream<String>.Continuation) { self.started = started }

    func prepare(_ url: String) async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            pending[url] = continuation
            started.yield(url)
        }
    }

    func release(_ url: String, _ result: Result<String?, Error>) {
        pending.removeValue(forKey: url)?.resume(with: result)
    }
}

@MainActor
private final class PrewarmTrace {
    var delivered: [(String, String?)] = []
    private let events: AsyncStream<String>.Continuation

    init(events: AsyncStream<String>.Continuation) { self.events = events }

    func deliver(_ clip: String, _ url: String?) {
        delivered.append((clip, url))
        events.yield(clip)
    }
}

final class IdleFirstPrewarmTests: XCTestCase {
    private enum Failure: Error { case failed }
    private typealias Item = IdleFirstPrewarm.Item<String, String>

    @MainActor
    func testIdleNilIsDeliveredBeforeConcurrentActionsAndFailuresAreIndependent() async {
        let (starts, startSink) = AsyncStream<String>.makeStream()
        let (events, eventSink) = AsyncStream<String>.makeStream()
        var started = starts.makeAsyncIterator()
        var delivered = events.makeAsyncIterator()
        let held = HeldPrepares(started: startSink)
        let trace = PrewarmTrace(events: eventSink)
        let task = Task {
            await IdleFirstPrewarm.run(
                idle: Item(clip: "idle", remoteURL: "idle", cachedURL: nil),
                actions: [Item(clip: "petting", remoteURL: "petting", cachedURL: nil),
                          Item(clip: "eating", remoteURL: "eating", cachedURL: nil)],
                prepare: { try await held.prepare($0) },
                deliver: { trace.deliver($0, $1) }
            )
        }
        let observed1 = await started.next()
        XCTAssertEqual(observed1, "idle")
        XCTAssertTrue(trace.delivered.isEmpty)
        await held.release("idle", .success(nil))
        let observed2 = await delivered.next()
        XCTAssertEqual(observed2, "idle")
        XCTAssertNil(trace.delivered[0].1)
        let actionStarts = [await started.next(), await started.next()]
        XCTAssertEqual(Set(actionStarts.compactMap { $0 }), Set(["petting", "eating"]))
        await held.release("eating", .success("eating.mov"))
        let observed3 = await delivered.next()
        XCTAssertEqual(observed3, "eating") // Petting still held.
        await held.release("petting", .failure(Failure.failed))
        await task.value
        XCTAssertEqual(trace.delivered.map(\.0), ["idle", "eating", "petting"])
        XCTAssertNil(trace.delivered.last?.1)
    }

    @MainActor
    func testCachedClipsSkipPrepare() async {
        let (starts, startSink) = AsyncStream<String>.makeStream()
        var started = starts.makeAsyncIterator()
        let (_, eventSink) = AsyncStream<String>.makeStream()
        let held = HeldPrepares(started: startSink)
        let trace = PrewarmTrace(events: eventSink)
        let task = Task {
            await IdleFirstPrewarm.run(
                idle: Item(clip: "idle", remoteURL: "idle", cachedURL: "idle.mov"),
                actions: [Item(clip: "petting", remoteURL: "petting", cachedURL: "petting.mov"),
                          Item(clip: "eating", remoteURL: "eating", cachedURL: nil)],
                prepare: { try await held.prepare($0) },
                deliver: { trace.deliver($0, $1) }
            )
        }
        let observed4 = await started.next()
        XCTAssertEqual(observed4, "eating")
        await held.release("eating", .success("eating.mov"))
        await task.value
        XCTAssertEqual(trace.delivered.first?.0, "idle")
        XCTAssertEqual(trace.delivered.first?.1, "idle.mov")
        XCTAssertTrue(trace.delivered.contains { $0 == "petting" && $1 == "petting.mov" })
    }

    @MainActor
    func testCancellationWhileIdleWaitsPreventsWritesAndActionLaunch() async {
        let (starts, startSink) = AsyncStream<String>.makeStream()
        var started = starts.makeAsyncIterator()
        let (_, eventSink) = AsyncStream<String>.makeStream()
        let held = HeldPrepares(started: startSink)
        let trace = PrewarmTrace(events: eventSink)
        let task = Task {
            await IdleFirstPrewarm.run(
                idle: Item(clip: "idle", remoteURL: "idle", cachedURL: nil),
                actions: [Item(clip: "petting", remoteURL: "petting", cachedURL: nil)],
                prepare: { try await held.prepare($0) },
                deliver: { trace.deliver($0, $1) }
            )
        }
        let observed5 = await started.next()
        XCTAssertEqual(observed5, "idle")
        task.cancel()
        await held.release("idle", .success("late.mov"))
        await task.value
        XCTAssertTrue(trace.delivered.isEmpty)
    }
}
