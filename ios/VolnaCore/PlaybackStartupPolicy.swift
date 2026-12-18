import Foundation

public enum PlaybackStartupIssue: Equatable, Sendable {
    case transient, offline, unauthorized, forbidden, rateLimited, unavailable, unsupported, device, cancelled

    public static func http(_ status: Int) -> Self {
        switch status {
        case 401: return .unauthorized
        case 403, 451: return .forbidden
        case 429: return .rateLimited
        case 408, 425, 500, 502, 503, 504: return .transient
        default: return .unavailable
        }
    }

    public static func network(_ code: URLError.Code) -> Self {
        switch code {
        case .cancelled: return .cancelled
        case .notConnectedToInternet, .dataNotAllowed: return .offline
        case .timedOut, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .resourceUnavailable:
            return .transient
        case .userAuthenticationRequired, .userCancelledAuthentication: return .unauthorized
        default: return .unavailable
        }
    }
}

/// A selection or explicit retry gets at most one recovery through the existing authorized resolver.
public struct PlaybackRetryBudget: Sendable {
    public private(set) var hasRetried = false
    public init() {}

    public mutating func take(_ issue: PlaybackStartupIssue, activeIntent: Bool) -> Bool {
        guard activeIntent, issue == .transient, !hasRetried else { return false }
        hasRetried = true
        return true
    }
}
