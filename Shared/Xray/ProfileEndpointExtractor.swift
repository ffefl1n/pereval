import Foundation

/// Lightweight inspection of a raw Xray configuration without building the core.
/// Used for UI summaries, latency checks (URL ping through a concrete outbound
/// and TCP fallback to the first server endpoint).
enum ProfileEndpointExtractor {
    struct Endpoint: Equatable, Sendable {
        let host: String
        let port: Int
    }

    struct Summary: Equatable, Sendable {
        let protocolName: String?
        let network: String?
        let hasBalancers: Bool
    }

    /// Protocols that never dial a remote proxy server on their own.
    private static let nonProxyProtocols: Set<String> = ["loopback", "blackhole", "dns", "freedom"]

    static func summarize(configRoot: [String: Any]) -> Summary {
        let outbounds = (configRoot["outbounds"] as? [[String: Any]]) ?? []
        let primary = outbounds.first { isProxyOutbound($0) }

        let protocolName = (primary?["protocol"] as? String)?.lowercased()
        var network: String?
        if let stream = primary?["streamSettings"] as? [String: Any],
           let rawNetwork = stream["network"] as? String,
           !rawNetwork.isEmpty {
            network = rawNetwork
        }
        let hasBalancers: Bool = {
            guard let balancers = configRoot["balancers"] as? [Any] else { return false }
            return !balancers.isEmpty
        }()
        return Summary(protocolName: protocolName, network: network, hasBalancers: hasBalancers)
    }

    /// First outbound that actually dials a proxy server (vless / vmess / trojan / ss / ...).
    /// Used as `outboundTag` for LibXray `pingBatch`.
    static func preferredOutboundTag(rawJSON: Data) -> String? {
        guard let root = parseRoot(rawJSON),
              let outbounds = root["outbounds"] as? [[String: Any]] else {
            return nil
        }
        for outbound in outbounds where isProxyOutbound(outbound) {
            if let tag = outbound["tag"] as? String, !tag.isEmpty {
                return tag
            }
        }
        return nil
    }

    /// First concrete server address/port found in the config (for TCP ping fallback).
    static func endpoint(rawJSON: Data) -> Endpoint? {
        guard let root = parseRoot(rawJSON),
              let outbounds = root["outbounds"] as? [[String: Any]] else {
            return nil
        }
        for outbound in outbounds where isProxyOutbound(outbound) {
            if let endpoint = endpoint(inOutbound: outbound) {
                return endpoint
            }
        }
        return nil
    }

    private static func parseRoot(_ data: Data) -> [String: Any]? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return object as? [String: Any]
    }

    private static func isProxyOutbound(_ outbound: [String: Any]) -> Bool {
        guard let rawProtocol = outbound["protocol"] as? String else { return false }
        let proto = rawProtocol.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if proto.isEmpty || nonProxyProtocols.contains(proto) {
            return false
        }
        return true
    }

    private static func endpoint(inOutbound outbound: [String: Any]) -> Endpoint? {
        guard let settings = outbound["settings"] as? [String: Any] else { return nil }

        if let vnext = settings["vnext"] as? [[String: Any]],
           let first = vnext.first,
           let endpoint = parseHostPort(host: first["address"], port: first["port"]) {
            return endpoint
        }
        if let servers = settings["servers"] as? [[String: Any]],
           let first = servers.first,
           let endpoint = parseHostPort(host: first["address"], port: first["port"]) {
            return endpoint
        }
        if let peers = settings["peers"] as? [[String: Any]],
           let first = peers.first,
           let rawEndpoint = first["endpoint"] as? String,
           let endpoint = parseEndpointString(rawEndpoint) {
            return endpoint
        }
        if let endpoint = parseHostPort(host: settings["address"], port: settings["port"]) {
            return endpoint
        }
        return nil
    }

    private static func parseHostPort(host: Any?, port: Any?) -> Endpoint? {
        guard let hostString = (host as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !hostString.isEmpty else {
            return nil
        }
        var portNumber: Int?
        if let number = port as? NSNumber {
            portNumber = number.intValue
        } else if let string = port as? String {
            portNumber = Int(string)
        }
        guard let portNumber, portNumber > 0, portNumber <= 65535 else { return nil }

        if hostString.hasPrefix("["), let close = hostString.firstIndex(of: "]") {
            let inner = String(hostString[hostString.index(after: hostString.startIndex)..<close])
            return Endpoint(host: inner, port: portNumber)
        }
        return Endpoint(host: hostString, port: portNumber)
    }

    private static func parseEndpointString(_ raw: String) -> Endpoint? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("[") {
            guard let close = trimmed.firstIndex(of: "]") else { return nil }
            let host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            let rest = trimmed[trimmed.index(after: close)...]
            guard rest.hasPrefix(":"), let port = Int(rest.dropFirst()), port > 0, port <= 65535 else { return nil }
            return Endpoint(host: host, port: port)
        }

        guard let colon = trimmed.lastIndex(of: ":") else { return nil }
        let host = String(trimmed[..<colon])
        guard let port = Int(trimmed[trimmed.index(after: colon)...]),
              !host.isEmpty, port > 0, port <= 65535 else {
            return nil
        }
        return Endpoint(host: host, port: port)
    }
}
