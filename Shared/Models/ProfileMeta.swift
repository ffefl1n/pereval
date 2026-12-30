import Foundation

/// Visual category of a location, derived from `meta.serverDescription`.
enum ProfileBadgeStyle: String, CaseIterable, Codable, Sendable {
    case auto
    case bypass
    case backup
    case neutral

    var sectionTitle: String {
        switch self {
        case .auto: return "Автовыбор"
        case .bypass: return "Обход"
        case .backup: return "Резерв"
        case .neutral: return "Локации"
        }
    }

    static func classify(_ description: String?) -> ProfileBadgeStyle {
        guard let raw = description?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return .neutral
        }
        if raw.contains("авто") || raw.contains("auto") || raw.contains("выбор") || raw.contains("select") {
            return .auto
        }
        if raw == "бс" || raw == "wl"
            || raw.contains("белый список") || raw.contains("белоспис")
            || raw.contains("обход") || raw.contains("bypass")
            || raw.contains("whitelist") || raw.contains("white-list") {
            return .bypass
        }
        if raw.contains("резерв") || raw.contains("backup") || raw.contains("запас") || raw.contains("fallback") {
            return .backup
        }
        return .neutral
    }
}

/// Lightweight index entry for one Xray configuration inside a subscription.
/// The raw configuration itself is stored on disk as-is (never rewritten).
struct ProfileMeta: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let remarks: String
    let serverDescription: String?
    let byteSize: Int
    let protocolName: String?
    let network: String?
    let hasBalancers: Bool

    init(
        id: String,
        remarks: String,
        serverDescription: String?,
        byteSize: Int,
        protocolName: String? = nil,
        network: String? = nil,
        hasBalancers: Bool = false
    ) {
        self.id = id
        self.remarks = remarks
        self.serverDescription = serverDescription
        self.byteSize = byteSize
        self.protocolName = protocolName
        self.network = network
        self.hasBalancers = hasBalancers
    }

    var badgeStyle: ProfileBadgeStyle {
        ProfileBadgeStyle.classify(serverDescription)
    }

    /// e.g. "VLESS · XHTTP", "VLESS", "TROJAN · WS"
    var transportSummary: String? {
        let proto = protocolName?.uppercased()
        let net = network?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""

        switch (proto, net.isEmpty) {
        case let (proto?, false):
            if net == "tcp" || net == "raw" {
                return proto
            }
            return "\(proto) · \(net.uppercased())"
        case let (proto?, true):
            return proto
        case let (nil, false):
            return net.uppercased()
        default:
            return nil
        }
    }
}

/// One section of the locations list (Автовыбор / Обход / Резерв / Локации).
struct ProfileGroup: Identifiable {
    let style: ProfileBadgeStyle
    let profiles: [ProfileMeta]

    var id: String { style.rawValue }
}

extension Array where Element == ProfileMeta {
    /// Stable grouping: auto → bypass → backup → neutral, preserving subscription order.
    var groupedByBadge: [ProfileGroup] {
        let order: [ProfileBadgeStyle] = [.auto, .bypass, .backup, .neutral]
        return order.compactMap { style in
            let items = filter { $0.badgeStyle == style }
            return items.isEmpty ? nil : ProfileGroup(style: style, profiles: items)
        }
    }
}
