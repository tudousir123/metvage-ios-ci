import Foundation

struct RefreshAllFeedScope: Equatable {
    let recommended: Bool
    let discover: Bool
    let following: Bool

    static let home = RefreshAllFeedScope(
        recommended: true, discover: false, following: false
    )
    static let all = RefreshAllFeedScope(
        recommended: true, discover: true, following: true
    )
}
