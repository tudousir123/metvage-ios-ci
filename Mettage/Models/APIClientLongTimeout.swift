import Foundation

enum APIClientLongTimeout {
    static let requestTimeout: TimeInterval = 190
    static let resourceTimeout: TimeInterval = 210

    static func resolve(_ injected: URLSession?) -> URLSession {
        injected ?? makeSession()
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = requestTimeout
        config.timeoutIntervalForResource = resourceTimeout
        config.waitsForConnectivity = true
        return URLSession(configuration: config)
    }
}
