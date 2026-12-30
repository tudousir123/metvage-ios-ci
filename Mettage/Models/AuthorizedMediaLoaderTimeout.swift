import Foundation

enum AuthorizedMediaLoaderTimeout {
    static let request: TimeInterval = 20
    static let resource: TimeInterval = 45

    static func apply(to configuration: URLSessionConfiguration) -> URLSessionConfiguration {
        let copy = configuration.copy() as! URLSessionConfiguration
        copy.timeoutIntervalForRequest = request
        copy.timeoutIntervalForResource = resource
        return copy
    }
}
