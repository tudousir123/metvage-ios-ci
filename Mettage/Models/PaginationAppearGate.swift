import Foundation

struct PaginationAppearGate {
    private var wasVisible = false

    mutating func setVisible(_ visible: Bool) -> Bool {
        let becameVisible = visible && !wasVisible
        wasVisible = visible
        return becameVisible
    }

    mutating func shouldLoad(visible: Bool, isLoading: Bool) -> Bool {
        if !visible {
            wasVisible = false
            return false
        }
        if isLoading { return false }
        return setVisible(true)
    }

    static func isFooterVisible(_ frame: CGRect, in viewportSize: CGSize) -> Bool {
        !frame.isNull && frame.intersects(CGRect(origin: .zero, size: viewportSize))
    }
}
