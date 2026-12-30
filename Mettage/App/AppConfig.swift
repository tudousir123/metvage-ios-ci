import Foundation

/// App-wide configuration knobs (base URL, feature keys).
enum AppConfig {
    /// Default placeholder cloud API backend (`http://198.51.100.10/api/v1`).
    /// For local Mac development, set Scheme environment variable:
    ///   METTAGE_API_BASE_URL=http://127.0.0.1:3000/api/v1
    /// ATS exceptions for both `198.51.100.10` and local networking are configured in Support/Info.plist.
    static let defaultCloudAPIBaseURL = URL(string: "http://198.51.100.10/api/v1")!

    static let apiBaseURL: URL = {
        if let override = ProcessInfo.processInfo.environment["METTAGE_API_BASE_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty,
           let url = URL(string: override) {
            return url
        }
        return defaultCloudAPIBaseURL
    }()

    /// UserDefaults key for the offline demo fallback toggle (Account page).
    static let offlineDemoModeKey = "mettage.offlineDemoMode"
}
