import Foundation

enum MettageLaunchRepository {
    enum Kind: Equatable {
        case localDemo
        case remote
    }

    static func kind(offlineDemoMode: Bool) -> Kind {
        offlineDemoMode ? .localDemo : .remote
    }
}
