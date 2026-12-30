import Foundation

/// File-based persistence inside the App Group container.
///
/// Layout:
/// ```
/// <AppGroup>/
///   subscriptions.json                 // [Subscription] (metadata only)
///   state.json                         // AppState (active subscription / profile)
///   profiles/<subscriptionID>/
///       index.json                     // [ProfileMeta] (lightweight UI index)
///       <profileID>.json               // raw Xray config, stored verbatim
///   runtime/
///       xray-config.json               // last runtime config passed to Xray
///       core.log                       // stderr of the extension (Xray logs)
///       last-error.txt                 // last tunnel start error
///   assets/
///       geoip.dat, geosite.dat         // lite geo files copied from the bundle
/// ```
///
/// The store is shared between the main actor (UI actions) and background tasks
/// (`SubscriptionService` imports, detached latency/preview loaders). All access is
/// therefore serialized by a recursive lock. Cross-process access (app vs. extension)
/// is safe because every file is written atomically (write to a temporary file + rename).
final class SubscriptionStore: @unchecked Sendable {
    static let shared = SubscriptionStore()

    private let fileManager = FileManager.default
    private let lock = NSRecursiveLock()
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    // MARK: - Paths

    func subscriptionsURL() throws -> URL {
        try AppGroup.fileURL("subscriptions.json")
    }

    func stateURL() throws -> URL {
        try AppGroup.fileURL("state.json")
    }

    func profilesRootURL() throws -> URL {
        try AppGroup.directory("profiles")
    }

    func profilesDirectory(subscriptionID: String) throws -> URL {
        try AppGroup.directory("profiles", subscriptionID)
    }

    func indexURL(subscriptionID: String) throws -> URL {
        try profilesDirectory(subscriptionID: subscriptionID).appendingPathComponent("index.json")
    }

    func profileURL(subscriptionID: String, profileID: String) throws -> URL {
        try profilesDirectory(subscriptionID: subscriptionID).appendingPathComponent("\(profileID).json")
    }

    // MARK: - Subscriptions

    func loadSubscriptions() throws -> [Subscription] {
        lock.lock()
        defer { lock.unlock() }

        let url = try subscriptionsURL()
        guard fileManager.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { return [] }
        return try decoder.decode([Subscription].self, from: data)
    }

    func saveSubscriptions(_ subscriptions: [Subscription]) throws {
        lock.lock()
        defer { lock.unlock() }

        try writeEncoded(subscriptions, to: try subscriptionsURL())
    }

    @discardableResult
    func upsertSubscription(_ subscription: Subscription) throws -> [Subscription] {
        lock.lock()
        defer { lock.unlock() }

        var all = try loadSubscriptions()
        if let index = all.firstIndex(where: { $0.id == subscription.id }) {
            all[index] = subscription
        } else {
            all.append(subscription)
        }
        try saveSubscriptions(all)
        return all
    }

    @discardableResult
    func removeSubscription(id: String) throws -> [Subscription] {
        lock.lock()
        defer { lock.unlock() }

        var all = try loadSubscriptions()
        all.removeAll { $0.id == id }
        try saveSubscriptions(all)
        try? fileManager.removeItem(at: profilesDirectory(subscriptionID: id))
        return all
    }

    // MARK: - Profile index and raw profiles

    func loadIndex(subscriptionID: String) throws -> [ProfileMeta] {
        lock.lock()
        defer { lock.unlock() }

        let url = try indexURL(subscriptionID: subscriptionID)
        guard fileManager.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { return [] }
        return try decoder.decode([ProfileMeta].self, from: data)
    }

    func saveIndex(_ index: [ProfileMeta], subscriptionID: String) throws {
        lock.lock()
        defer { lock.unlock() }

        try writeEncoded(index, to: try indexURL(subscriptionID: subscriptionID))
    }

    /// Loads the raw Xray config exactly as it came in the subscription.
    func loadRawProfile(subscriptionID: String, profileID: String) throws -> Data {
        lock.lock()
        defer { lock.unlock() }

        let url = try profileURL(subscriptionID: subscriptionID, profileID: profileID)
        return try Data(contentsOf: url, options: [.mappedIfSafe])
    }

    // MARK: - App state

    func loadState() throws -> AppState {
        lock.lock()
        defer { lock.unlock() }

        let url = try stateURL()
        guard fileManager.fileExists(atPath: url.path) else { return AppState() }
        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { return AppState() }
        return (try? decoder.decode(AppState.self, from: data)) ?? AppState()
    }

    func saveState(_ state: AppState) throws {
        lock.lock()
        defer { lock.unlock() }

        try writeEncoded(state, to: try stateURL())
    }

    // MARK: - Writing helpers

    private func write(_ data: Data, to url: URL) throws {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private func writeEncoded<T: Encodable>(_ value: T, to url: URL) throws {
        let data = try encoder.encode(value)
        try write(data, to: url)
    }
}
