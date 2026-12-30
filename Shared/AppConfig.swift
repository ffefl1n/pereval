import Foundation

/// Central configuration shared by the app and the PacketTunnel extension.
///
/// Bundle identifiers, App Group and entitlements must stay in sync with:
///   - project.yml (PRODUCT_BUNDLE_IDENTIFIER)
///   - App/App.entitlements
///   - PacketTunnel/PacketTunnel.entitlements
enum AppConfig {
    // MARK: - Identifiers

    static let appBundleIdentifier = "com.ffeflin.pereval"
    static let tunnelBundleIdentifier = "com.ffeflin.pereval.PacketTunnel"
    static let appGroupIdentifier = "group.com.ffeflin.pereval"

    // MARK: - Local SOCKS5 endpoint (Xray inbound <-> HevSocks5Tunnel)

    static let socksHost = "127.0.0.1"
    static let socksPort = 10808

    // MARK: - TUN parameters (must match the YAML passed to HevSocks5Tunnel)

    /// Virtual peer address required by NEPacketTunnelNetworkSettings (TEST-NET-1, never dialed).
    static let tunnelRemoteAddress = "192.0.2.1"
    static let tunnelIPv4Address = "172.19.0.1"
    static let tunnelIPv4SubnetMask = "255.255.255.252"
    static let tunnelIPv6Address = "fd00:1::1"
    static let tunnelIPv6PrefixLength = 126
    static let tunnelMTU = 8500
    static let tunnelDNSServers = ["1.1.1.1", "8.8.8.8"]

    // MARK: - Subscription

    static let subscriptionUserAgent = "Happ/1.0"
    static let maxSubscriptionBytes = 64 * 1024 * 1024

    // MARK: - Latency checks

    static let pingTestURL = "https://www.gstatic.com/generate_204"
    static let pingTimeoutSeconds = 5
    static let pingBatchSize = 5

    // MARK: - Lite geo assets (copied into App Group by the extension)

    /// geoip.dat in Resources/Geo contains only these categories.
    static let liteGeoIPCodes: Set<String> = ["ru", "private"]
    /// geosite.dat in Resources/Geo contains only these categories.
    static let liteGeoSiteCodes: Set<String> = ["ru", "category-ru", "private"]

    /// Geo references that can be resolved with the lite geo files.
    static let liteGeoReferences: Set<String> = [
        "geoip:ru",
        "geoip:private",
        "geosite:ru",
        "geosite:category-ru",
        "geosite:private"
    ]
}
