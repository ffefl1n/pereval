import Foundation
import CryptoKit

enum SubscriptionError: LocalizedError {
    case invalidURL(String)
    case network(String)
    case httpStatus(Int, String)
    case emptyResponse
    case tooLarge(Int)
    case notJSONArray(String)
    case noProfiles

    var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Некорректная ссылка подписки: \(raw)"
        case .network(let detail):
            return "Сетевая ошибка при загрузке подписки: \(detail)"
        case .httpStatus(let code, let host):
            return "Сервер \(host) ответил HTTP \(code)"
        case .emptyResponse:
            return "Сервер вернул пустой ответ"
        case .tooLarge(let bytes):
            return "Ответ подписки слишком большой: \(bytes) байт"
        case .notJSONArray(let detail):
            return detail
        case .noProfiles:
            return "В подписке не найдено ни одной валидной конфигурации Xray (нужен JSON-массив объектов с непустой секцией outbounds)"
        }
    }
}

struct SubscriptionSnapshot: Sendable {
    let subscription: Subscription
    let profiles: [ProfileMeta]
}

/// Parser for `profile-title`, `subscription-userinfo`, `profile-update-interval`,
/// `support-url`, `profile-web-page-url` and `content-disposition` response headers.
enum SubscriptionHeaders {
    struct Parsed {
        var title: String?
        var userInfo: SubscriptionUserInfo?
        var updateIntervalHours: Int?
        var supportURL: String?
        var webPageURL: String?
        var fileName: String?
    }

    static func parse(_ headers: [AnyHashable: Any]) -> Parsed {
        var lookup: [String: String] = [:]
        for (key, value) in headers {
            lookup[String(describing: key).lowercased()] = String(describing: value)
        }

        var parsed = Parsed()
        if let raw = lookup["profile-title"], let title = decodeHeaderText(raw), !title.isEmpty {
            parsed.title = title
        }
        if let raw = lookup["subscription-userinfo"] {
            parsed.userInfo = parseUserInfo(raw)
        }
        if let raw = lookup["profile-update-interval"] {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let hours = Int(trimmed), hours > 0 {
                parsed.updateIntervalHours = hours
            }
        }
        if let raw = lookup["support-url"], let value = decodeHeaderText(raw), !value.isEmpty {
            parsed.supportURL = value
        }
        if let raw = lookup["profile-web-page-url"], let value = decodeHeaderText(raw), !value.isEmpty {
            parsed.webPageURL = value
        }
        if let raw = lookup["content-disposition"] {
            parsed.fileName = parseFileName(raw)
        }
        return parsed
    }

    /// Handles `base64:<payload>`, percent-encoded values and plain UTF-8.
    static func decodeHeaderText(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.lowercased().hasPrefix("base64:") {
            let payload = String(trimmed.dropFirst("base64:".count))
            guard let data = decodeBase64(payload), let text = String(data: data, encoding: .utf8) else {
                return nil
            }
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? nil : cleaned
        }
        if trimmed.contains("%"), let decoded = trimmed.removingPercentEncoding, !decoded.isEmpty {
            return decoded
        }
        return trimmed
    }

    static func decodeBase64(_ value: String) -> Data? {
        var normalized = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let remainder = normalized.count % 4
        if remainder > 0 {
            normalized += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: normalized, options: [.ignoreUnknownCharacters])
    }

    /// `upload=1; download=2; total=3; expire=1790000000`
    static func parseUserInfo(_ raw: String) -> SubscriptionUserInfo? {
        var upload: Int64 = 0
        var download: Int64 = 0
        var total: Int64 = 0
        var expire: Date?
        var found = false

        for part in raw.split(separator: ";") {
            let pieces = part.split(separator: "=", maxSplits: 1).map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard pieces.count == 2 else { continue }
            let key = pieces[0].lowercased()
            let value = pieces[1]

            switch key {
            case "upload":
                if let parsed = Int64(value) { upload = max(0, parsed); found = true }
            case "download":
                if let parsed = Int64(value) { download = max(0, parsed); found = true }
            case "total":
                if let parsed = Int64(value) { total = max(0, parsed); found = true }
            case "expire":
                if let parsed = Int64(value), parsed > 0 {
                    expire = Date(timeIntervalSince1970: TimeInterval(parsed))
                    found = true
                }
            default:
                break
            }
        }
        guard found else { return nil }
        return SubscriptionUserInfo(upload: upload, download: download, total: total, expire: expire)
    }

    /// Extracts `filename*=UTF-8''...` or `filename="..."` from Content-Disposition.
    static func parseFileName(_ disposition: String) -> String? {
        if let range = disposition.range(of: "filename*=", options: [.caseInsensitive]) {
            var value = String(disposition[range.upperBound...])
            if let semicolon = value.firstIndex(of: ";") {
                value = String(value[..<semicolon])
            }
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            if let quoteRange = value.range(of: "''") {
                value = String(value[quoteRange.upperBound...])
            }
            if let decoded = value.removingPercentEncoding, !decoded.isEmpty {
                return decoded
            }
        }
        if let range = disposition.range(of: "filename=", options: [.caseInsensitive]) {
            var value = String(disposition[range.upperBound...])
            if let semicolon = value.firstIndex(of: ";") {
                value = String(value[..<semicolon])
            }
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            if !value.isEmpty {
                return value
            }
        }
        return nil
    }
}

enum SHA256Hex {
    static func of(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Downloads a subscription (JSON array of ready-to-use Xray configs, Happ / v2rayN
/// "JSON Subscription" format) and imports every element as a separate file.
///
/// Memory profile:
///   * the response body is held once as `Data`;
///   * `JSONArrayScanner` walks the top-level array and hands out slices;
///   * each element is parsed only for its small metadata (`remarks`, `meta`,
///     outbound protocol summary) and immediately written to disk verbatim;
///   * no `vless://` links are produced and no combined "all servers" JSON is built.
final class SubscriptionService: @unchecked Sendable {
    private let store: SubscriptionStore
    private let session: URLSession

    init(store: SubscriptionStore = .shared) {
        self.store = store
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 180
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpAdditionalHeaders = [
            "User-Agent": AppConfig.subscriptionUserAgent,
            "Accept": "application/json, text/plain, */*"
        ]
        self.session = URLSession(configuration: configuration)
    }

    /// Fetches the subscription and atomically replaces its profiles.
    /// - Parameters:
    ///   - url: subscription URL.
    ///   - existingSubscriptionID: when refreshing a saved subscription, its id (keeps `id` stable).
    func refresh(url: URL, existingSubscriptionID: String? = nil) async throws -> SubscriptionSnapshot {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            throw SubscriptionError.invalidURL(url.absoluteString)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue(AppConfig.subscriptionUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SubscriptionError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SubscriptionError.httpStatus(0, host)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw SubscriptionError.httpStatus(http.statusCode, host)
        }
        guard !data.isEmpty else {
            throw SubscriptionError.emptyResponse
        }
        guard data.count <= AppConfig.maxSubscriptionBytes else {
            throw SubscriptionError.tooLarge(data.count)
        }

        return try importPayload(
            data: data,
            headers: http.allHeaderFields,
            url: url,
            existingSubscriptionID: existingSubscriptionID
        )
    }

    // MARK: - Import

    private func importPayload(
        data: Data,
        headers: [AnyHashable: Any],
        url: URL,
        existingSubscriptionID: String?
    ) throws -> SubscriptionSnapshot {
        let fileManager = FileManager.default
        let subscriptionID = existingSubscriptionID ?? String(SHA256Hex.of(Data(url.absoluteString.utf8)).prefix(16))

        let profilesRoot = try store.profilesRootURL()
        let stagingDirectory = profilesRoot.appendingPathComponent(
            "\(subscriptionID).staging-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)

        var shouldRemoveStaging = true
        defer {
            if shouldRemoveStaging {
                try? fileManager.removeItem(at: stagingDirectory)
            }
        }

        var index: [ProfileMeta] = []
        var usedIDs = Set<String>()
        var skipped = 0

        do {
            try JSONArrayScanner.forEachElement(in: data) { slice, elementIndex in
                let parsedObject = try? JSONSerialization.jsonObject(with: slice, options: [.fragmentsAllowed])
                guard let object = parsedObject as? [String: Any] else {
                    skipped += 1
                    return
                }
                guard let outbounds = object["outbounds"] as? [Any], !outbounds.isEmpty else {
                    skipped += 1
                    return
                }

                let rawRemarks = ((object["remarks"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let remarks = rawRemarks.isEmpty ? "Локация \(elementIndex + 1)" : rawRemarks

                var serverDescription: String?
                if let meta = object["meta"] as? [String: Any] {
                    let rawDescription = ((meta["serverDescription"] as? String) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !rawDescription.isEmpty {
                        serverDescription = rawDescription
                    }
                }

                let summary = ProfileEndpointExtractor.summarize(configRoot: object)

                // Content-addressed ID: stable across subscription refreshes while the
                // configuration stays byte-identical.
                let sliceData = Data(slice)
                let digest = SHA256Hex.of(sliceData)
                var profileID = String(digest.prefix(16))
                var suffix = 1
                while usedIDs.contains(profileID) {
                    suffix += 1
                    profileID = "\(String(digest.prefix(12)))-\(suffix)"
                }
                usedIDs.insert(profileID)

                let fileURL = stagingDirectory.appendingPathComponent("\(profileID).json")
                try sliceData.write(to: fileURL, options: .atomic)

                index.append(
                    ProfileMeta(
                        id: profileID,
                        remarks: remarks,
                        serverDescription: serverDescription,
                        byteSize: sliceData.count,
                        protocolName: summary.protocolName,
                        network: summary.network,
                        hasBalancers: summary.hasBalancers
                    )
                )
            }
        } catch let error as JSONArrayScannerError {
            throw SubscriptionError.notJSONArray(error.localizedDescription)
        } catch {
            throw error
        }

        guard !index.isEmpty else {
            throw SubscriptionError.noProfiles
        }

        let indexData = try JSONEncoder().encode(index)
        try indexData.write(to: stagingDirectory.appendingPathComponent("index.json"), options: .atomic)

        // Atomic swap of the live profile directory.
        let liveDirectory = profilesRoot.appendingPathComponent(subscriptionID, isDirectory: true)
        let backupDirectory = profilesRoot.appendingPathComponent(
            "\(subscriptionID).old-\(UUID().uuidString)",
            isDirectory: true
        )
        let hadLiveDirectory = fileManager.fileExists(atPath: liveDirectory.path)
        if hadLiveDirectory {
            try fileManager.moveItem(at: liveDirectory, to: backupDirectory)
        }
        do {
            try fileManager.moveItem(at: stagingDirectory, to: liveDirectory)
        } catch {
            if hadLiveDirectory {
                try? fileManager.moveItem(at: backupDirectory, to: liveDirectory)
            }
            throw error
        }
        shouldRemoveStaging = false
        if hadLiveDirectory {
            try? fileManager.removeItem(at: backupDirectory)
        }

        let parsedHeaders = SubscriptionHeaders.parse(headers)
        let title = parsedHeaders.title ?? parsedHeaders.fileName ?? url.host ?? "Подписка"
        let subscription = Subscription(
            id: subscriptionID,
            url: url,
            title: title,
            updatedAt: Date(),
            userInfo: parsedHeaders.userInfo,
            profileCount: index.count,
            skippedCount: skipped,
            updateIntervalHours: parsedHeaders.updateIntervalHours,
            supportURL: parsedHeaders.supportURL,
            webPageURL: parsedHeaders.webPageURL
        )
        _ = try store.upsertSubscription(subscription)

        // Keep the active selection consistent: if this subscription is active (or nothing
        // was selected yet), preserve the selected profile when it still exists.
        let allSubscriptions = (try? store.loadSubscriptions()) ?? [subscription]
        var state = try store.loadState()
        let activeExists = state.activeSubscriptionID.map { activeID in
            allSubscriptions.contains { $0.id == activeID }
        } ?? false

        if !activeExists || state.activeSubscriptionID == subscriptionID {
            state.activeSubscriptionID = subscriptionID
            if state.activeProfileID == nil || !index.contains(where: { $0.id == state.activeProfileID }) {
                state.activeProfileID = index.first?.id
            }
            try store.saveState(state)
        }

        return SubscriptionSnapshot(subscription: subscription, profiles: index)
    }
}
