import Foundation

enum PetVideoCacheSessionClear {
    static func shouldClear(
        previousUserId: String?,
        incomingUserId: String?,
        sessionEnded: Bool
    ) -> Bool {
        if sessionEnded { return true }
        guard let previous = previousUserId?.trimmingCharacters(in: .whitespacesAndNewlines),
              let incoming = incomingUserId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !previous.isEmpty, !incoming.isEmpty else { return false }
        return previous != incoming
    }
}
