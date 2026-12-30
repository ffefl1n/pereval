import Foundation
import NetworkExtension
import Observation

enum AppTab: Hashable {
    case home
    case servers
    case subscriptions
    case settings
}

/// Portable JSON backup of the subscription list.
struct BackupSubscription: Codable, Sendable {
    var url: URL
    var title: String
    var updateIntervalHours: Int?
}

struct BackupPayload: Codable, Sendable {
    var version: Int
    var exportedAt: Date
    var subscriptions: [BackupSubscription]
}

enum BannerStyle: Equatable {
    case info
    case success
    case warning
    case error
}

struct BannerMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let style: BannerStyle
    let autoDismiss: Bool
}

/// Everything the Diagnostics screen needs to know about the runtime config that the
/// adapter produces for the currently selected profile.
struct RuntimePreview: Sendable {
    let subscriptionID: String
    let profileID: String
    let prettyJSON: String
    let compactBytes: Int
    let warnings: [String]
    let outboundCount: Int
    let balancerTags: [String]
    let hasObservatory: Bool
    let geoReferences: [String]
}

/// A single latency check job handed to a background task.
private struct PingJob: Sendable {
    let key: String
    let subscriptionID: String
    let profileID: String
}

/// Application state and actions. One instance is created by `PerevalApp` and
/// injected into the SwiftUI hierarchy through `.environment(model)`.
@Observable
@MainActor
final class AppModel {
    // MARK: - Navigation & banners

    var selectedTab: AppTab = .home
    var banner: BannerMessage?

    // MARK: - Persisted data (App Group)

    var subscriptions: [Subscription] = []
    var profilesBySubscription: [String: [ProfileMeta]] = [:]
    var state = AppState()
    var deviceHWID: String = ""

    /// Set when the App Group container itself is unavailable (missing entitlement).
    var appGroupError: String?

    // MARK: - VPN status

    var vpnStatus: NEVPNStatus = .invalid
    var vpnError: String?
    var tunnelError: String?
    var sessionStartedAt: Date?
    var now = Date()

    // MARK: - Traffic statistics

    var stats: TunnelStats = .empty
    var downloadSpeed: Double = 0
    var uploadSpeed: Double = 0

    // MARK: - Subscription operations

    var isAddingSubscription = false
    var updatingSubscriptionIDs: Set<String> = []
    var isRefreshingAll = false
    var switchingProfileKey: String?

    // MARK: - Latency

    var latencies: [String: PingOutcome] = [:]
    var pingingKeys: Set<String> = []
    var isPingingAll = false

    // MARK: - Diagnostics

    var coreLog = ""
    var logSizeBytes: Int64 = 0
    var runtimePreview: RuntimePreview?
    var runtimePreviewError: String?
    var isBuildingPreview = false
    var xrayVersion = ""

    // MARK: - Dependencies & internals

    @ObservationIgnored private let store: SubscriptionStore
    @ObservationIgnored private let subscriptionService: SubscriptionService
    @ObservationIgnored private let latencyService: LatencyService
    @ObservationIgnored private let tunnelManager: TunnelManager
    @ObservationIgnored private var tickerTask: Task<Void, Never>?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    @ObservationIgnored private var didBootstrap = false
    @ObservationIgnored private var isFetchingStats = false
    @ObservationIgnored private var lastStatsSample: (stats: TunnelStats, time: Date)?
    @ObservationIgnored private var lastRuntimeErrorShown: String?

    init(
        store: SubscriptionStore = .shared,
        subscriptionService: SubscriptionService? = nil,
        latencyService: LatencyService? = nil,
        tunnelManager: TunnelManager? = nil
    ) {
        self.store = store
        self.subscriptionService = subscriptionService ?? SubscriptionService(store: store)
        self.latencyService = latencyService ?? LatencyService(store: store)
        self.tunnelManager = tunnelManager ?? TunnelManager()
        self.deviceHWID = DeviceIdentity.currentHWID()
    }

    // MARK: - Derived state

    var activeSubscription: Subscription? {
        guard let id = state.activeSubscriptionID else { return nil }
        return subscriptions.first { $0.id == id }
    }

    var activeProfile: ProfileMeta? {
        guard let subscriptionID = state.activeSubscriptionID,
              let profileID = state.activeProfileID else {
            return nil
        }
        return profilesBySubscription[subscriptionID]?.first { $0.id == profileID }
    }

    var isSubscriptionOperationRunning: Bool {
        isAddingSubscription || isRefreshingAll || !updatingSubscriptionIDs.isEmpty
    }

    var isTunnelActive: Bool {
        switch vpnStatus {
        case .connecting, .connected, .reasserting:
            return true
        default:
            return false
        }
    }

    var statusTitle: String {
        if switchingProfileKey != nil, vpnStatus != .disconnected, vpnStatus != .invalid {
            return "Переключение…"
        }
        switch vpnStatus {
        case .connected:
            return "Подключено"
        case .connecting:
            return "Подключение…"
        case .disconnecting:
            return "Отключение…"
        case .reasserting:
            return "Переподключение…"
        case .disconnected, .invalid:
            return "Отключено"
        @unknown default:
            return "Неизвестно"
        }
    }

    var elapsedSeconds: TimeInterval {
        guard vpnStatus == .connected, let sessionStartedAt else { return 0 }
        return max(0, now.timeIntervalSince(sessionStartedAt))
    }

    static func latencyKey(subscriptionID: String, profileID: String) -> String {
        "\(subscriptionID)|\(profileID)"
    }

    func profiles(for subscriptionID: String) -> [ProfileMeta] {
        profilesBySubscription[subscriptionID] ?? []
    }

    func isActive(subscriptionID: String, profileID: String) -> Bool {
        state.activeSubscriptionID == subscriptionID && state.activeProfileID == profileID
    }

    func isUpdating(_ subscription: Subscription) -> Bool {
        updatingSubscriptionIDs.contains(subscription.id)
    }

    func latency(subscriptionID: String, profileID: String) -> PingOutcome? {
        latencies[Self.latencyKey(subscriptionID: subscriptionID, profileID: profileID)]
    }

    func isPinging(subscriptionID: String, profileID: String) -> Bool {
        pingingKeys.contains(Self.latencyKey(subscriptionID: subscriptionID, profileID: profileID))
    }

    // MARK: - Bootstrap

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true

        tunnelManager.onStatusChange = { [weak self] status in
            Task { @MainActor [weak self] in
                self?.handleVPNStatusChange(status)
            }
        }

        do {
            try reloadFromDisk(saveNormalizedState: true)
        } catch {
            appGroupError = error.localizedDescription
        }

        tunnelError = RuntimeErrorFile.read()
        lastRuntimeErrorShown = tunnelError

        do {
            _ = try await tunnelManager.loadOrCreate()
            vpnStatus = tunnelManager.currentStatus
            if vpnStatus == .connected {
                sessionStartedAt = tunnelManager.connectedDate ?? Date()
                now = Date()
            }
        } catch {
            vpnError = error.localizedDescription
        }

        startTicker()
        await refreshRuntimePreview()
    }

    private func reloadFromDisk(saveNormalizedState: Bool) throws {
        let loadedSubscriptions = try store.loadSubscriptions()
        var loadedProfiles: [String: [ProfileMeta]] = [:]
        for subscription in loadedSubscriptions {
            loadedProfiles[subscription.id] = (try? store.loadIndex(subscriptionID: subscription.id)) ?? []
        }
        subscriptions = loadedSubscriptions
        profilesBySubscription = loadedProfiles
        state = try store.loadState()
        normalizeSelection(save: saveNormalizedState)
    }

    private func normalizeSelection(save: Bool) {
        let candidateSubscriptions = subscriptions.filter {
            !(profilesBySubscription[$0.id] ?? []).isEmpty
        }

        var newState = state
        if let currentSubscription = candidateSubscriptions.first(where: { $0.id == newState.activeSubscriptionID }) {
            let profiles = profilesBySubscription[currentSubscription.id] ?? []
            if let currentProfileID = newState.activeProfileID,
               profiles.contains(where: { $0.id == currentProfileID }) {
                // Selection is still valid.
            } else {
                newState.activeProfileID = profiles.first?.id
            }
        } else if let firstSubscription = candidateSubscriptions.first {
            newState.activeSubscriptionID = firstSubscription.id
            newState.activeProfileID = profilesBySubscription[firstSubscription.id]?.first?.id
        } else {
            newState = AppState()
        }

        guard newState != state else { return }
        state = newState
        if save {
            try? store.saveState(newState)
        }
    }

    // MARK: - Ticker (session timer + traffic stats)

    private func startTicker() {
        tickerTask?.cancel()
        tickerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { break }
                await self?.tick()
            }
        }
    }

    private func tick() async {
        now = Date()
        checkRuntimeError()
        if vpnStatus == .connected, !isFetchingStats {
            // Do not block the timer on a provider message: the extension may be
            // starting/stopping, and sendMessage has its own bounded timeout.
            Task { [weak self] in
                await self?.fetchStats()
            }
        }
    }

    private func fetchStats() async {
        guard !isFetchingStats, vpnStatus == .connected else { return }
        isFetchingStats = true
        defer { isFetchingStats = false }

        do {
            let data = try await tunnelManager.sendMessage(TunnelMessage.stats)
            guard let data, let snapshot = try? TunnelCoding.decode(data) else { return }

            let sampleTime = Date()
            if let previous = lastStatsSample {
                let interval = sampleTime.timeIntervalSince(previous.time)
                if interval > 0.05 {
                    let downloadDelta = snapshot.downloadBytes - previous.stats.downloadBytes
                    let uploadDelta = snapshot.uploadBytes - previous.stats.uploadBytes
                    downloadSpeed = downloadDelta > 0 ? Double(downloadDelta) / interval : 0
                    uploadSpeed = uploadDelta > 0 ? Double(uploadDelta) / interval : 0
                }
            }

            stats = snapshot
            lastStatsSample = (snapshot, sampleTime)
            if sessionStartedAt == nil {
                sessionStartedAt = tunnelManager.connectedDate ?? snapshot.startedAt
            }
        } catch {
            // The extension can briefly reject messages while starting or stopping.
        }
    }

    private func handleVPNStatusChange(_ status: NEVPNStatus) {
        let previous = vpnStatus
        vpnStatus = status
        now = Date()

        switch status {
        case .connected:
            sessionStartedAt = tunnelManager.connectedDate ?? sessionStartedAt ?? Date()
            lastStatsSample = nil
            tunnelError = nil
            vpnError = nil
            showBanner("VPN подключён", style: .success)

        case .disconnected, .invalid:
            let hadSession = sessionStartedAt != nil
                || previous == .connected
                || previous == .connecting
                || previous == .reasserting
                || previous == .disconnecting

            sessionStartedAt = nil
            stats = .empty
            lastStatsSample = nil
            downloadSpeed = 0
            uploadSpeed = 0

            if hadSession {
                checkRuntimeError()
            }

        default:
            break
        }
    }

    private func checkRuntimeError() {
        guard let message = RuntimeErrorFile.read() else { return }
        guard message != lastRuntimeErrorShown else { return }
        lastRuntimeErrorShown = message
        tunnelError = message
        showBanner("Ошибка VPN: \(message)", style: .error)
    }

    // MARK: - Connect / disconnect

    func toggleConnection() async {
        guard switchingProfileKey == nil else { return }
        switch vpnStatus {
        case .disconnecting:
            return
        case .connected, .connecting, .reasserting:
            tunnelManager.stop()
        case .disconnected, .invalid:
            await connect()
        @unknown default:
            await connect()
        }
    }

    private func connect() async {
        guard activeProfile != nil, activeSubscription != nil else {
            showBanner("Сначала добавьте подписку и выберите сервер.", style: .warning)
            selectedTab = .subscriptions
            return
        }

        RuntimeErrorFile.clear()
        tunnelError = nil
        vpnError = nil
        lastRuntimeErrorShown = nil

        do {
            let manager = try await tunnelManager.loadOrCreate()
            guard manager.isEnabled else { throw TunnelManagerError.disabled }
            try tunnelManager.start()
            vpnError = nil
        } catch {
            vpnError = error.localizedDescription
            showBanner("Не удалось запустить VPN: \(error.localizedDescription)", style: .error)
        }
    }

    /// Stops the tunnel and waits (bounded) until the system reports `disconnected`.
    private func stopTunnelAndWait(timeout: TimeInterval = 6) async {
        tunnelManager.stop()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if vpnStatus == .disconnected || vpnStatus == .invalid {
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    // MARK: - Location selection

    func selectProfile(subscriptionID: String, profileID: String) async {
        guard switchingProfileKey == nil else { return }
        guard profilesBySubscription[subscriptionID]?.contains(where: { $0.id == profileID }) == true else {
            return
        }
        guard state.activeSubscriptionID != subscriptionID || state.activeProfileID != profileID else {
            await refreshRuntimePreview()
            return
        }

        let wasActive = isTunnelActive
        switchingProfileKey = Self.latencyKey(subscriptionID: subscriptionID, profileID: profileID)
        defer { switchingProfileKey = nil }

        let newState = AppState(activeSubscriptionID: subscriptionID, activeProfileID: profileID)
        do {
            try store.saveState(newState)
            state = newState
        } catch {
            showBanner("Не удалось сохранить выбор локации: \(error.localizedDescription)", style: .error)
            return
        }

        await refreshRuntimePreview()

        guard wasActive else { return }

        showBanner("Переключение локации…", style: .info, autoDismiss: false)
        await stopTunnelAndWait()

        RuntimeErrorFile.clear()
        tunnelError = nil
        vpnError = nil
        lastRuntimeErrorShown = nil

        do {
            let manager = try await tunnelManager.loadOrCreate()
            guard manager.isEnabled else { throw TunnelManagerError.disabled }
            try tunnelManager.start()
            vpnError = nil
        } catch {
            vpnError = error.localizedDescription
            showBanner("Не удалось переподключить VPN: \(error.localizedDescription)", style: .error)
        }
    }

    // MARK: - Subscription management

    /// Normalizes user input like `example.com/sub` or `https://example.com/sub`.
    nonisolated static func normalizedSubscriptionURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty,
              let url = components.url else {
            return nil
        }
        return url
    }

    /// Adds (or refreshes) a subscription. Returns `nil` on success or a user-facing
    /// error message for the "add subscription" sheet.
    func addSubscription(urlString: String, title: String? = nil) async -> String? {
        guard !isSubscriptionOperationRunning else {
            return "Дождитесь завершения текущей операции с подписками."
        }
        guard let url = Self.normalizedSubscriptionURL(from: urlString) else {
            return "Некорректный адрес ссылки подписки."
        }

        isAddingSubscription = true
        defer { isAddingSubscription = false }

        do {
            let snapshot = try await subscriptionService.refresh(url: url)
            let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmedTitle.isEmpty {
                var updated = snapshot.subscription
                updated.title = trimmedTitle
                _ = try store.upsertSubscription(updated)
            }
            try reloadFromDisk(saveNormalizedState: true)
            await refreshRuntimePreview()

            let displayTitle = trimmedTitle.isEmpty ? snapshot.subscription.title : trimmedTitle
            var text = "Подписка «\(displayTitle)» добавлена: узлов \(snapshot.profiles.count)"
            if snapshot.subscription.skippedCount > 0 {
                text += ", пропущено элементов: \(snapshot.subscription.skippedCount)"
            }
            showBanner(text, style: .success)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Device identity

    /// Saves a user-supplied UUID as the persistent HWID. Returns an error message on failure.
    func setDeviceHWID(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let uuid = UUID(uuidString: trimmed) else {
            return "Укажите корректный UUID."
        }
        let normalized = uuid.uuidString
        guard DeviceIdentity.save(normalized) else {
            return "Не удалось сохранить HWID."
        }
        deviceHWID = normalized
        showBanner("HWID сохранён", style: .success)
        return nil
    }

    // MARK: - Backup

    func makeBackupData() -> Data? {
        let payload = BackupPayload(
            version: 1,
            exportedAt: Date(),
            subscriptions: subscriptions.map {
                BackupSubscription(
                    url: $0.url,
                    title: $0.title,
                    updateIntervalHours: $0.updateIntervalHours
                )
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(payload)
    }

    /// Restores subscriptions from a backup by re-fetching each subscription URL.
    /// Returns a user-facing error only for unrecoverable failures.
    func importBackup(data: Data) async -> String? {
        guard !isSubscriptionOperationRunning else {
            return "Дождитесь завершения текущей операции с подписками."
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload: BackupPayload
        do {
            payload = try decoder.decode(BackupPayload.self, from: data)
        } catch {
            return "Некорректный файл резервной копии: \(error.localizedDescription)"
        }
        guard !payload.subscriptions.isEmpty else {
            return "В резервной копии нет подписок."
        }

        let existingByURL = Dictionary(
            subscriptions.map { ($0.url.absoluteString, $0.id) },
            uniquingKeysWith: { first, _ in first }
        )

        isRefreshingAll = true
        defer { isRefreshingAll = false }

        var restored = 0
        var failures: [String] = []

        for item in payload.subscriptions {
            do {
                let snapshot = try await subscriptionService.refresh(
                    url: item.url,
                    existingSubscriptionID: existingByURL[item.url.absoluteString]
                )
                let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedTitle.isEmpty && trimmedTitle != snapshot.subscription.title {
                    var updated = snapshot.subscription
                    updated.title = trimmedTitle
                    _ = try store.upsertSubscription(updated)
                }
                restored += 1
            } catch {
                failures.append("\(item.title): \(error.localizedDescription)")
            }
        }

        do {
            try reloadFromDisk(saveNormalizedState: true)
            await refreshRuntimePreview()
        } catch {
            return "Не удалось сохранить восстановленные подписки: \(error.localizedDescription)"
        }

        if failures.isEmpty {
            showBanner("Резервная копия успешно восстановлена!", style: .success)
        } else {
            let first = failures.first ?? ""
            showBanner(
                "Восстановлено: \(restored), с ошибкой: \(failures.count). \(first)",
                style: .warning
            )
        }
        return nil
    }

    func refreshSubscription(_ subscription: Subscription) async {
        guard !isSubscriptionOperationRunning else {
            showBanner("Дождитесь завершения текущей операции с подписками.", style: .info)
            return
        }

        updatingSubscriptionIDs.insert(subscription.id)
        defer { updatingSubscriptionIDs.remove(subscription.id) }

        do {
            let snapshot = try await subscriptionService.refresh(
                url: subscription.url,
                existingSubscriptionID: subscription.id
            )
            try reloadFromDisk(saveNormalizedState: true)
            await refreshRuntimePreview()
            showBanner("Подписка «\(snapshot.subscription.title)» обновлена", style: .success)
        } catch {
            showBanner("Не удалось обновить «\(subscription.title)»: \(error.localizedDescription)", style: .error)
        }
    }

    func refreshAllSubscriptions() async {
        guard !isSubscriptionOperationRunning else {
            showBanner("Дождитесь завершения текущей операции с подписками.", style: .info)
            return
        }
        guard !subscriptions.isEmpty else {
            showBanner("Подписок пока нет.", style: .info)
            return
        }

        isRefreshingAll = true
        defer { isRefreshingAll = false }

        var updated = 0
        var failures: [String] = []

        for subscription in subscriptions {
            do {
                _ = try await subscriptionService.refresh(
                    url: subscription.url,
                    existingSubscriptionID: subscription.id
                )
                updated += 1
            } catch {
                failures.append("\(subscription.title): \(error.localizedDescription)")
            }
        }

        do {
            try reloadFromDisk(saveNormalizedState: true)
            await refreshRuntimePreview()
        } catch {
            showBanner("Не удалось перечитать данные подписок: \(error.localizedDescription)", style: .error)
            return
        }

        if failures.isEmpty {
            showBanner("Обновлены все подписки: \(updated)", style: .success)
        } else {
            let first = failures.first ?? ""
            showBanner(
                "Обновлено: \(updated), с ошибкой: \(failures.count). \(first)",
                style: .warning
            )
        }
    }

    func removeSubscription(_ subscription: Subscription) async {
        guard !isSubscriptionOperationRunning else {
            showBanner("Дождитесь завершения текущей операции с подписками.", style: .info)
            return
        }

        let wasActive = state.activeSubscriptionID == subscription.id
        if wasActive && isTunnelActive {
            await stopTunnelAndWait()
        }

        do {
            subscriptions = try store.removeSubscription(id: subscription.id)
            if wasActive {
                state = AppState()
                try? store.saveState(state)
            }

            let prefix = "\(subscription.id)|"
            latencies = latencies.filter { !$0.key.hasPrefix(prefix) }
            pingingKeys = pingingKeys.filter { !$0.hasPrefix(prefix) }

            try reloadFromDisk(saveNormalizedState: true)
            await refreshRuntimePreview()
            showBanner("Подписка «\(subscription.title)» удалена", style: .success)
        } catch {
            showBanner("Не удалось удалить подписку: \(error.localizedDescription)", style: .error)
        }
    }

    // MARK: - Latency checks

    /// URL ping of a single location through its Xray outbound (LibXray `pingBatch`).
    func pingURL(subscriptionID: String, profileID: String) async {
        let key = Self.latencyKey(subscriptionID: subscriptionID, profileID: profileID)
        guard !pingingKeys.contains(key) else { return }
        pingingKeys.insert(key)
        defer { pingingKeys.remove(key) }

        let store = self.store
        let service = self.latencyService
        let url = AppConfig.pingTestURL
        let timeout = AppConfig.pingTimeoutSeconds

        let outcome: PingOutcome = await Task.detached(priority: .userInitiated) { () -> PingOutcome in
            let raw: Data
            do {
                raw = try store.loadRawProfile(subscriptionID: subscriptionID, profileID: profileID)
            } catch {
                return .failure("не удалось прочитать конфигурацию: \(error.localizedDescription)")
            }
            let outcomes = service.pingURL(
                items: [LatencyService.PingTarget(id: "single", rawJSON: raw)],
                url: url,
                timeoutSeconds: timeout
            )
            return outcomes["single"] ?? .failure("нет результата проверки")
        }.value

        latencies[key] = outcome
    }

    /// TCP connect time to the first concrete server endpoint of the configuration.
    func pingTCP(subscriptionID: String, profileID: String) async {
        let key = Self.latencyKey(subscriptionID: subscriptionID, profileID: profileID)
        guard !pingingKeys.contains(key) else { return }
        pingingKeys.insert(key)
        defer { pingingKeys.remove(key) }

        let store = self.store
        let lookup: (endpoint: ProfileEndpointExtractor.Endpoint?, error: String?) =
            await Task.detached(priority: .userInitiated) { () -> (ProfileEndpointExtractor.Endpoint?, String?) in
                do {
                    let raw = try store.loadRawProfile(subscriptionID: subscriptionID, profileID: profileID)
                    guard let endpoint = ProfileEndpointExtractor.endpoint(rawJSON: raw) else {
                        return (nil, "в конфигурации не найден адрес сервера для TCP ping")
                    }
                    return (endpoint, nil)
                } catch {
                    return (nil, error.localizedDescription)
                }
            }.value

        if let error = lookup.error {
            latencies[key] = .failure(error)
            return
        }
        guard let endpoint = lookup.endpoint else {
            latencies[key] = .failure("не найден адрес сервера")
            return
        }

        let outcome = await latencyService.tcpPing(host: endpoint.host, port: endpoint.port)
        latencies[key] = outcome
    }

    /// URL ping of all locations (optionally limited to one subscription), in batches of 5.
    func pingAllURL(subscriptionID: String? = nil) async {
        guard !isPingingAll else { return }
        isPingingAll = true
        defer { isPingingAll = false }

        let subscriptionIDs = subscriptionID.map { [$0] } ?? subscriptions.map(\.id)
        var jobs: [PingJob] = []
        for sid in subscriptionIDs {
            for profile in profilesBySubscription[sid] ?? [] {
                let key = Self.latencyKey(subscriptionID: sid, profileID: profile.id)
                if !pingingKeys.contains(key) {
                    jobs.append(PingJob(key: key, subscriptionID: sid, profileID: profile.id))
                }
            }
        }

        guard !jobs.isEmpty else {
            showBanner("Нет локаций для проверки.", style: .info)
            return
        }

        pingingKeys.formUnion(jobs.map(\.key))
        defer {
            for job in jobs {
                pingingKeys.remove(job.key)
            }
        }

        let store = self.store
        let service = self.latencyService
        let url = AppConfig.pingTestURL
        let timeout = AppConfig.pingTimeoutSeconds

        var offset = 0
        while offset < jobs.count {
            let end = min(offset + AppConfig.pingBatchSize, jobs.count)
            let chunk = Array(jobs[offset..<end])

            let outcomes: [String: PingOutcome] = await Task.detached(priority: .userInitiated) { () -> [String: PingOutcome] in
                var targets: [LatencyService.PingTarget] = []
                var results: [String: PingOutcome] = [:]

                for job in chunk {
                    do {
                        let raw = try store.loadRawProfile(subscriptionID: job.subscriptionID, profileID: job.profileID)
                        targets.append(LatencyService.PingTarget(id: job.key, rawJSON: raw))
                    } catch {
                        results[job.key] = .failure("не удалось прочитать конфигурацию")
                    }
                }

                if !targets.isEmpty {
                    let batchResults = service.pingURL(items: targets, url: url, timeoutSeconds: timeout)
                    results.merge(batchResults) { _, new in new }
                }
                return results
            }.value

            for job in chunk {
                latencies[job.key] = outcomes[job.key] ?? .failure("нет результата проверки")
                pingingKeys.remove(job.key)
            }
            offset = end
        }
    }

    // MARK: - Diagnostics

    func refreshDiagnostics() async {
        await loadXrayVersionIfNeeded()
        await refreshRuntimePreview()
        await refreshLog()
    }

    private func loadXrayVersionIfNeeded() async {
        guard xrayVersion.isEmpty else { return }
        xrayVersion = "…"
        let version = await Task.detached(priority: .utility) { () -> String in
            LibXrayBridge.xrayVersion()
        }.value
        xrayVersion = version
    }

    /// Builds the runtime config preview (same adapter as the extension) on a background task.
    func refreshRuntimePreview() async {
        guard let subscriptionID = state.activeSubscriptionID,
              let profileID = state.activeProfileID else {
            runtimePreview = nil
            runtimePreviewError = nil
            isBuildingPreview = false
            return
        }

        isBuildingPreview = true
        let store = self.store

        let outcome: (preview: RuntimePreview?, error: String?) =
            await Task.detached(priority: .utility) { () -> (RuntimePreview?, String?) in
                do {
                    let raw = try store.loadRawProfile(subscriptionID: subscriptionID, profileID: profileID)
                    let adapted = try RuntimeConfigBuilder.build(rawProfile: raw)
                    let preview = RuntimePreview(
                        subscriptionID: subscriptionID,
                        profileID: profileID,
                        prettyJSON: adapted.prettyJSON,
                        compactBytes: adapted.runtimeJSON.utf8.count,
                        warnings: adapted.warnings,
                        outboundCount: adapted.outboundCount,
                        balancerTags: adapted.balancerTags,
                        hasObservatory: adapted.hasObservatory,
                        geoReferences: adapted.geoReferences
                    )
                    return (preview, nil)
                } catch {
                    return (nil, error.localizedDescription)
                }
            }.value

        // Discard a stale result if the user selected another location in the meantime.
        guard state.activeSubscriptionID == subscriptionID, state.activeProfileID == profileID else {
            return
        }

        isBuildingPreview = false
        runtimePreview = outcome.preview
        runtimePreviewError = outcome.error
    }

    func refreshLog() async {
        let result: (text: String, size: Int64) = await Task.detached(priority: .utility) { () -> (text: String, size: Int64) in
            let text = CoreLog.tail(maxBytes: 48 * 1024)
            let size = CoreLog.sizeBytes()
            return (text, size)
        }.value

        if coreLog != result.text {
            coreLog = result.text
        }
        logSizeBytes = result.size
    }

    // MARK: - Banners

    func showBanner(_ text: String, style: BannerStyle = .info, autoDismiss: Bool = true) {
        let message = BannerMessage(text: text, style: style, autoDismiss: autoDismiss)
        banner = message
        bannerTask?.cancel()
        guard autoDismiss else { return }

        bannerTask = Task { [weak self] in
            let delay: Duration = style == .error ? .seconds(7) : .seconds(4)
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            if self?.banner?.id == message.id {
                self?.banner = nil
            }
        }
    }

    func dismissBanner() {
        bannerTask?.cancel()
        banner = nil
    }
}
