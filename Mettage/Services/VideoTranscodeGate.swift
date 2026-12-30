import Foundation

actor VideoTranscodeGate {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Void, Error>
    }

    private var running = false
    private var waiters: [Waiter] = []

    internal var waitingCount: Int { waiters.count }

    func run(_ operation: @Sendable () async throws -> Void) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await acquire(id)
        } onCancel: {
            Task { await self.cancel(id) }
        }

        defer { release() }
        try Task.checkCancellation()
        try await operation()
    }

    private func acquire(_ id: UUID) async throws {
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, Error>) in
            if Task.isCancelled {
                continuation.resume(throwing: CancellationError())
            } else if running {
                waiters.append(Waiter(id: id, continuation: continuation))
            } else {
                running = true
                continuation.resume()
            }
        }
    }

    private func cancel(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    private func release() {
        if waiters.isEmpty {
            running = false
        } else {
            waiters.removeFirst().continuation.resume()
        }
    }
}
