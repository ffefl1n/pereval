import Foundation

/// Result of a latency check for one location.
struct PingOutcome: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Real HTTP request performed through the Xray outbound (LibXray `pingBatch`).
        case url
        /// Direct TCP connect to the first server endpoint of the location.
        case tcp
        case failed
    }

    var milliseconds: Int?
    var kind: Kind
    var error: String?

    static func url(_ milliseconds: Int) -> PingOutcome {
        PingOutcome(milliseconds: milliseconds, kind: .url, error: nil)
    }

    static func tcp(_ milliseconds: Int) -> PingOutcome {
        PingOutcome(milliseconds: milliseconds, kind: .tcp, error: nil)
    }

    static func failure(_ message: String) -> PingOutcome {
        PingOutcome(milliseconds: nil, kind: .failed, error: message)
    }

    var isSuccess: Bool {
        kind != .failed && milliseconds != nil
    }
}
