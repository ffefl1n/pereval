import CoreFoundation
import Foundation

enum XrayConfigAdapterError: LocalizedError {
    case notJSONObject(String)
    case missingOutbounds
    case emptyOutbounds
    case serializationFailed(String)

    var errorDescription: String? {
        switch self {
        case .notJSONObject(let detail):
            return "Конфигурация Xray не является JSON-объектом: \(detail)"
        case .missingOutbounds:
            return "В конфигурации Xray отсутствует секция outbounds"
        case .emptyOutbounds:
            return "Секция outbounds в конфигурации Xray пуста"
        case .serializationFailed(let detail):
            return "Не удалось сериализовать итоговую конфигурацию Xray: \(detail)"
        }
    }
}

/// Result of adapting one subscription profile to the runtime environment.
struct AdaptedXrayConfig {
    /// Compact JSON that is passed to LibXray `runXray` (and written to `runtime/xray-config.json`).
    let runtimeJSON: String
    let warnings: [String]
    let outboundCount: Int
    let balancerTags: [String]
    let hasObservatory: Bool
    let replacedInboundTags: [String]
    let geoReferences: [String]

    /// Formatted copy for display on the diagnostics screen.
    var prettyJSON: String {
        JSONFormatting.prettyString(from: runtimeJSON)
    }
}

/// Runtime Config Adapter.
///
/// Takes exactly one raw Xray configuration from the subscription and prepares it for
/// running inside `NEPacketTunnelProvider`:
///
///   * `outbounds` (after flattening the legacy nested `settings.vnext` / `settings.servers`
///     schemas removed in Xray v26), `routing`, `balancers`, `observatory`, `dns`, `policy`
///     and every other section that is not explicitly listed below are preserved untouched,
///     so internal `loopback` chains, `observatory` + balancers (`leastLoad` / `leastPing` /
///     `roundRobin`) and DNS/policy logic keep working exactly as the subscription author intended.
///   * `inbounds` is replaced with a single local SOCKS5 inbound on 127.0.0.1:10808
///     (`udp: true`, sniffing enabled) — HevSocks5Tunnel forwards the TUN traffic into it.
///   * `log` is forced to `warning` with access log disabled (stderr is redirected to a file
///     in the App Group by the extension, so memory is not wasted on logs).
///   * `remarks` / `meta` (Happ / v2rayN metadata) are removed from the config.
///   * `env` gets `xray.location.asset` pointing to the lite geo files in the App Group and
///     (optionally) enables LibXray connection tracking for `resetConnections`.
enum XrayConfigAdapter {
    static let socksInboundTag = "socks-in"
    static let logLevel = "warning"

    /// SOCKS5 inbound that HevSocks5Tunnel connects to.
    static func socksInbound() -> [String: Any] {
        [
            "tag": socksInboundTag,
            "listen": AppConfig.socksHost,
            "port": AppConfig.socksPort,
            "protocol": "socks",
            "settings": [
                "auth": "noauth",
                "udp": true,
                "userLevel": 0
            ] as [String: Any],
            "sniffing": [
                "enabled": true,
                "destOverride": ["http", "tls", "quic"],
                "metadataOnly": false,
                "routeOnly": false
            ] as [String: Any]
        ]
    }

    private static let protocolsUsingVnext: Set<String> = ["vless", "vmess"]
    private static let protocolsUsingServers: Set<String> = ["trojan", "shadowsocks", "socks", "http"]

    /// Xray-core v26 removed the nested outbound schemas:
    ///   * VLESS / VMess: `settings.vnext[0]` + `users[0]` → flat `settings`
    ///     (`address`, `port`, `id`, `encryption`, `flow`, …);
    ///   * Trojan / Shadowsocks / SOCKS / HTTP: `settings.servers[0]` → flat
    ///     `settings` (`address`, `port`, credentials, … directly in `settings`).
    ///
    /// Subscriptions built by Happ / v2rayN still contain the old nested form,
    /// so the adapter flattens it before handing the config to LibXray.
    /// Returns human-readable warnings for diagnostics.
    @discardableResult
    static func migrateLegacyOutboundSettings(in root: inout [String: Any]) -> [String] {
        guard let rawOutbounds = root["outbounds"] as? [Any] else { return [] }

        var outbounds = rawOutbounds
        var warnings: [String] = []
        var changed = false

        for index in outbounds.indices {
            guard var outbound = outbounds[index] as? [String: Any],
                  let rawProtocol = outbound["protocol"] as? String,
                  let settings = outbound["settings"] as? [String: Any] else {
                continue
            }
            let proto = rawProtocol.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let listKey: String
            if protocolsUsingVnext.contains(proto) {
                listKey = "vnext"
            } else if protocolsUsingServers.contains(proto) {
                listKey = "servers"
            } else {
                continue
            }
            guard let rawList = settings[listKey],
                  let entries = rawList as? [[String: Any]],
                  let first = entries.first else {
                continue
            }

            let tag = (outbound["tag"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "#\(index)"
            var flat = settings
            flat.removeValue(forKey: listKey)

            if listKey == "vnext" {
                if entries.count > 1 {
                    warnings.append(
                        "Outbound «\(tag)» (\(proto)): в settings.vnext \(entries.count) серверов, "
                        + "Xray v26 поддерживает один — оставлен первый."
                    )
                }
                for (key, value) in first where key != "users" {
                    flat[key] = value
                }
                if let users = first["users"] as? [[String: Any]] {
                    if users.count > 1 {
                        warnings.append(
                            "Outbound «\(tag)» (\(proto)): в settings.vnext.users \(users.count) пользователей, "
                            + "Xray v26 поддерживает одного — оставлен первый."
                        )
                    }
                    if let user = users.first {
                        for (key, value) in user {
                            // VMess AEAD no longer uses alterId.
                            if proto == "vmess" && key == "alterId" { continue }
                            flat[key] = value
                        }
                    }
                }
            } else if proto == "socks" || proto == "http" {
                if entries.count > 1 {
                    warnings.append(
                        "Outbound «\(tag)» (\(proto)): в settings.servers \(entries.count) серверов, "
                        + "Xray v26 поддерживает один — оставлен первый."
                    )
                }
                for (key, value) in first where key != "users" {
                    flat[key] = value
                }
                if let users = first["users"] as? [[String: Any]] {
                    if users.count > 1 {
                        warnings.append(
                            "Outbound «\(tag)» (\(proto)): в settings.servers.users \(users.count) пользователей, "
                            + "Xray v26 поддерживает одного — оставлен первый."
                        )
                    }
                    if let user = users.first {
                        for (key, value) in user {
                            flat[key] = value
                        }
                    }
                }
            } else {
                // Trojan / Shadowsocks: all fields already live in each server entry.
                if entries.count > 1 {
                    warnings.append(
                        "Outbound «\(tag)» (\(proto)): в settings.servers \(entries.count) серверов, "
                        + "Xray v26 поддерживает один — оставлен первый."
                    )
                }
                for (key, value) in first {
                    // Trojan flow was removed in Xray v26.
                    if proto == "trojan" && key == "flow" { continue }
                    flat[key] = value
                }
            }

            outbound["settings"] = flat
            outbounds[index] = outbound
            changed = true
            warnings.append(
                "Outbound «\(tag)» (\(proto)): устаревший settings.\(listKey) преобразован в плоский settings."
            )
        }

        if changed {
            root["outbounds"] = outbounds
        }
        return warnings
    }

    /// Returns a JSON string compatible with LibXray for auxiliary calls that
    /// bypass `adapt` (for example `pingBatch`): only legacy outbound settings
    /// are migrated; inbounds/env/routing are left as-is.
    static func libXrayCompatibleJSON(_ rawProfile: Data) -> String? {
        guard let parsed = try? JSONSerialization.jsonObject(with: rawProfile, options: [.fragmentsAllowed]),
              var root = parsed as? [String: Any] else {
            return nil
        }
        migrateLegacyOutboundSettings(in: &root)
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    static func adapt(
        rawProfile: Data,
        assetDirectory: String,
        enableConnectionTracking: Bool = true
    ) throws -> AdaptedXrayConfig {
        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: rawProfile, options: [.fragmentsAllowed])
        } catch {
            throw XrayConfigAdapterError.notJSONObject("не удалось разобрать JSON: \(error.localizedDescription)")
        }
        guard var root = parsed as? [String: Any] else {
            throw XrayConfigAdapterError.notJSONObject("корень конфигурации должен быть JSON-объектом")
        }

        // outbounds is mandatory; only the removed nested settings schema is migrated below.
        guard let rawOutbounds = root["outbounds"] else {
            throw XrayConfigAdapterError.missingOutbounds
        }
        guard let outbounds = rawOutbounds as? [Any], !outbounds.isEmpty else {
            throw XrayConfigAdapterError.emptyOutbounds
        }
        let migrationWarnings = migrateLegacyOutboundSettings(in: &root)
        let migratedOutbounds = (root["outbounds"] as? [Any]) ?? outbounds
        let outboundDictionaries = migratedOutbounds.compactMap { $0 as? [String: Any] }

        let originalInbounds = (root["inbounds"] as? [[String: Any]]) ?? []
        let originalInboundTags = originalInbounds.compactMap { $0["tag"] as? String }

        let balancerTags: [String] = ((root["balancers"] as? [[String: Any]]) ?? []).compactMap { $0["tag"] as? String }
        let hasObservatory: Bool = {
            guard let observatory = root["observatory"] as? [String: Any] else { return false }
            return !observatory.isEmpty
        }()

        // 1. Remove Happ / v2rayN metadata — it is not part of the Xray config schema.
        root.removeValue(forKey: "remarks")
        root.removeValue(forKey: "meta")

        // 2. Logging: warnings/errors only, no access log.
        root["log"] = [
            "loglevel": logLevel,
            "access": "none",
            "dnsLog": false
        ] as [String: Any]

        // 3. Replace inbounds with the single local SOCKS5 inbound.
        root["inbounds"] = [socksInbound()]

        // 4. Runtime environment. LibXray/Xray-core applies root.env via os.Setenv while
        //    loading the config; the extension additionally calls setenv() before runXray.
        var env: [String: String] = [:]
        if let existing = root["env"] as? [String: Any] {
            for (key, value) in existing {
                if let string = stringifyEnvValue(value) {
                    env[key] = string
                }
            }
        }
        env["xray.location.asset"] = assetDirectory
        if enableConnectionTracking {
            env["libxray.conntrack"] = "true"
        }
        root["env"] = env

        // 5. Serialize compactly.
        let runtimeData: Data
        do {
            runtimeData = try JSONSerialization.data(withJSONObject: root, options: [])
        } catch {
            throw XrayConfigAdapterError.serializationFailed(error.localizedDescription)
        }
        guard let runtimeJSON = String(data: runtimeData, encoding: .utf8) else {
            throw XrayConfigAdapterError.serializationFailed("результат не является корректным UTF-8")
        }

        // 6. Diagnostics: warn about rules that silently stop matching after adaptation.
        var warnings: [String] = migrationWarnings
        var replacedInboundTags: [String] = []

        if let routing = root["routing"] as? [String: Any], let rules = routing["rules"] as? [[String: Any]] {
            var referencedTags = Set<String>()
            for rule in rules {
                if let tags = rule["inboundTag"] as? [String] {
                    referencedTags.formUnion(tags)
                } else if let tag = rule["inboundTag"] as? String {
                    referencedTags.insert(tag)
                }
            }
            let affected = referencedTags.intersection(Set(originalInboundTags)).sorted()
            if !affected.isEmpty {
                replacedInboundTags = affected
                warnings.append(
                    "Правила routing ссылаются на inboundTag [\(affected.joined(separator: ", "))] из исходных inbounds. "
                    + "Исходные inbounds заменены на «\(socksInboundTag)», поэтому такие правила не сработают."
                )
            }
        }

        let geoReferences = GeoReferenceScanner.scan(in: root)
        let unsupportedGeo = geoReferences.filter { !AppConfig.liteGeoReferences.contains($0) }
        if !unsupportedGeo.isEmpty {
            warnings.append(
                "Конфигурация использует geo-категории, которых нет в lite-файлах: \(unsupportedGeo.joined(separator: ", ")). "
                + "Правила с ними будут проигнорированы (в сборке только ru / category-ru / private)."
            )
        }
        if outboundDictionaries.isEmpty {
            warnings.append("В outbounds нет ни одного JSON-объекта — Xray может не принять конфигурацию.")
        }

        return AdaptedXrayConfig(
            runtimeJSON: runtimeJSON,
            warnings: warnings,
            outboundCount: outboundDictionaries.count,
            balancerTags: balancerTags,
            hasObservatory: hasObservatory,
            replacedInboundTags: replacedInboundTags,
            geoReferences: geoReferences
        )
    }

    private static func stringifyEnvValue(_ value: Any) -> String? {
        if let string = value as? String {
            return string
        }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        return nil
    }
}

/// Finds `geosite:<code>`, `geoip:<code>`, `ext:geosite.dat:<code>`, `ext:geoip.dat:<code>`
/// references in arbitrary strings of a config (routing rules, DNS rules, balancers, ...).
enum GeoReferenceScanner {
    private static let expressions: [NSRegularExpression] = {
        let patterns = [
            #"(geoip|geosite):([A-Za-z0-9_\-]+)"#,
            #"ext:(geoip|geosite)\.dat:([A-Za-z0-9_\-]+)"#
        ]
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }()

    static func scan(in object: Any) -> [String] {
        var references = Set<String>()
        walk(object) { string in
            for expression in expressions {
                let nsString = string as NSString
                let fullRange = NSRange(location: 0, length: nsString.length)
                for match in expression.matches(in: string, options: [], range: fullRange) where match.numberOfRanges >= 3 {
                    let kind = nsString.substring(with: match.range(at: 1)).lowercased()
                    let code = nsString.substring(with: match.range(at: 2)).lowercased()
                    references.insert("\(kind):\(code)")
                }
            }
        }
        return references.sorted()
    }

    private static func walk(_ value: Any, _ visit: (String) -> Void) {
        if let string = value as? String {
            visit(string)
        } else if let array = value as? [Any] {
            for item in array {
                walk(item, visit)
            }
        } else if let dictionary = value as? [String: Any] {
            for (key, item) in dictionary {
                visit(key)
                walk(item, visit)
            }
        }
    }
}
