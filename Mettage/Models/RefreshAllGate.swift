import Foundation

actor RefreshAllGate {
    private var inFlight: Task<Void, Error>?
    private var token: UInt64 = 0
    private var waiters = 0

    internal var waitingCount: Int { waiters }

    func run(_ work: @escaping @Sendable () async -> Void) async {
        try? await run { () async throws -> Void in await work() }
    }

    func run(_ work: @escaping @Sendable () async throws -> Void) async throws {
        if let inFlight {
            waiters += 1
            defer { waiters -= 1 }
            try await inFlight.value
            return
        }
        token &+= 1
        let myToken = token
        let task = Task<Void, Error> { try await work() }
        inFlight = task
        Task.detached { [myToken] in
            _ = await task.result
            await self.finish(myToken)
        }
        do {
            try await task.value
            finish(myToken)
        } catch {
            if !Task.isCancelled {
                finish(myToken)
            }
            throw error
        }
    }

    private func finish(_ myToken: UInt64) {
        if token == myToken {
            inFlight = nil
        }
    }
}
