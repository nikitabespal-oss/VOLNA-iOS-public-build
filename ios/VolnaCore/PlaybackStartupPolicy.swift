import Foundation

public enum PlaybackStartupIssue: Equatable, Sendable {
    case transient, offline, unauthorized, forbidden, rateLimited, unavailable, invalidDescriptor, unsupported, noCompatibleFormat, device, cancelled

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

public enum PlaybackAudioFormat: String, CaseIterable, Hashable, Sendable {
    case aacMP4 = "aac-mp4", aac, mp3

    /// Same provider-authorized candidate set; avoid leading with AAC-in-MP4 on iPhone.
    public static let initialRequestOrder: [Self] = [.mp3, .aacMP4, .aac]

    public var displayName: String {
        switch self { case .aacMP4: return "AAC / MP4"; case .aac: return "AAC"; case .mp3: return "MP3" }
    }

    public var alternatives: [Self] {
        switch self { case .aacMP4: return [.mp3, .aac]; case .aac: return [.mp3, .aacMP4]; case .mp3: return [.aacMP4, .aac] }
    }

    /// If the CDN URL supplies no recognized media extension, hint the provider-declared
    /// container to AVFoundation. It still validates the bytes; do not override a file suffix.
    public func mimeHint(pathExtension: String) -> String? {
        guard !["mp3", "mp4", "m4a", "aac", "mov", "wav", "aif", "aiff", "flac", "caf", "m3u8", "m4p", "ts"].contains(pathExtension.lowercased()) else { return nil }
        switch self { case .mp3: return "audio/mpeg"; case .aacMP4: return "audio/mp4"; case .aac: return "audio/aac" }
    }
}

public enum PlaybackStreamTransport: String, Sendable {
    case direct = "raw", existingTemporary = "encraw", catalog = "catalog"
}

public struct PlaybackStreamIdentity: Equatable, Sendable {
    public let format: PlaybackAudioFormat
    public let transport: PlaybackStreamTransport
    public let fingerprint: String

    public init(format: PlaybackAudioFormat, transport: PlaybackStreamTransport, fingerprint: String) {
        self.format = format; self.transport = transport; self.fingerprint = fingerprint
    }

    public func isAlternative(to failed: Self) -> Bool {
        !fingerprint.isEmpty && !failed.fingerprint.isEmpty && format != failed.format && fingerprint != failed.fingerprint && transport != .existingTemporary
    }
}

public enum PlaybackRecovery: Equatable, Sendable { case refresh, alternativeFormat }

/// A selection or explicit retry gets at most one recovery, including a format change.
public struct PlaybackRetryBudget: Sendable {
    public private(set) var recovery: PlaybackRecovery?
    public var hasRetried: Bool { recovery != nil }
    public init() {}

    public mutating func take(_ issue: PlaybackStartupIssue, activeIntent: Bool, alternateAvailable: Bool = false) -> PlaybackRecovery? {
        guard activeIntent, recovery == nil else { return nil }
        switch issue {
        case .transient: recovery = .refresh
        case .unsupported where alternateAvailable: recovery = .alternativeFormat
        default: break
        }
        return recovery
    }
}
