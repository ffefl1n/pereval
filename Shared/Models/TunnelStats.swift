import Foundation

/// Snapshot returned by the PacketTunnel extension through `handleAppMessage`.
///
/// Byte counters come from `hev_socks5_tunnel_stats`:
///   - `uploadBytes`   = hev tx_bytes = traffic read from the TUN device (device -> proxy)
///   - `downloadBytes` = hev rx_bytes = traffic written to the TUN device (proxy -> device)
struct TunnelStats: Codable, Equatable, Sendable {
    var uploadBytes: Int64
    var downloadBytes: Int64
    var xrayRunning: Bool
    var profileID: String?
    var startedAt: Date?
    var sampledAt: Date

    static let empty = TunnelStats(
        uploadBytes: 0,
        downloadBytes: 0,
        xrayRunning: false,
        profileID: nil,
        startedAt: nil,
        sampledAt: Date()
    )
}

/// Commands understood by `PacketTunnelProvider.handleAppMessage`.
enum TunnelMessage {
    static let stats = "stats"
    static let resetConnections = "reset"
}

/// Explicit ISO-8601 coding for messages exchanged between the app and the extension.
enum TunnelCoding {
    static func encode(_ stats: TunnelStats) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(stats)
    }

    static func decode(_ data: Data) throws -> TunnelStats {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TunnelStats.self, from: data)
    }
}
