import Foundation

enum VideoTranscodeThermal {
    static func shouldStart(
        thermal: ProcessInfo.ThermalState,
        isBackground: Bool
    ) -> Bool {
        guard !isBackground else { return false }
        switch thermal {
        case .nominal, .fair:
            return true
        case .serious, .critical:
            return false
        @unknown default:
            return false
        }
    }
}
