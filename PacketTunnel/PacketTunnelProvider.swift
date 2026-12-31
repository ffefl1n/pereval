import Darwin
import Foundation
import NetworkExtension

enum PacketTunnelError: LocalizedError {
    case noActiveProfile
    case profileUnreadable(String)
    case tunDescriptorUnavailable
    case tunnelSettingsTimedOut
    case tunnelSettingsFailed(String)

    var errorDescription: String? {
        switch self {
        case .noActiveProfile:
            return "Не выбрана активная локация. Откройте приложение, выберите подписку и локацию, затем повторите подключение."
        case .profileUnreadable(let detail):
            return "Не удалось прочитать конфигурацию Xray из App Group: \(detail)"
        case .tunDescriptorUnavailable:
            return "Не удалось получить файловый дескриптор TUN-интерфейса (KVC и поиск utun-сокета не дали результата)."
        case .tunnelSettingsTimedOut:
            return "Истекло время ожидания применения настроек TUN-интерфейса (setTunnelNetworkSettings)."
        case .tunnelSettingsFailed(let detail):
            return "Не удалось применить настройки TUN-интерфейса: \(detail)"
        }
    }
}

/// NEPacketTunnelProvider that wires:
///
///   iOS TUN (NEPacketTunnelProvider)
///       -> HevSocks5Tunnel (lwIP-based tun2socks in-process, reads/writes the utun fd)
///           -> local SOCKS5 127.0.0.1:10808
///               -> LibXray / Xray-core (runXray with the adapted subscription profile)
///
/// The extension reads the selected raw profile from the App Group on every start,
/// adapts it with `XrayConfigAdapter`, copies lite geo assets, redirects stderr into
/// `<AppGroup>/runtime/core.log` and runs the whole stack in this process.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let workQueue = DispatchQueue(label: "com.ffeflin.pereval.packet-tunnel.startup", qos: .userInitiated)
    private let stateLock = NSLock()

    private var stopping = false
    private var xrayStarted = false
    private var hevTunnel: HevTunnel?
    private var activeProfileID: String?
    private var sessionStartedAt: Date?

    // MARK: - Lifecycle

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        // Clear a stop request that may have been left over from a previous session.
        // This must happen synchronously, before the asynchronous startup begins:
        // stopTunnel() may legitimately arrive while runStart() is still queued.
        stateLock.lock()
        stopping = false
        stateLock.unlock()

        workQueue.async { [weak self] in
            guard let self else {
                completionHandler(nil)
                return
            }
            self.runStart(completionHandler: completionHandler)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        CoreLog.appendHeader("stopTunnel reason=\(reason.rawValue)")

        stateLock.lock()
        stopping = true
        let hev = hevTunnel
        stateLock.unlock()

        // Stop hev first so no new SOCKS5 sessions are opened, then stop Xray-core.
        hev?.stop()

        // Safe even if startup is still in flight: LibXrayBridge serializes Invoke calls
        // on a dedicated queue and stopXray is a no-op when nothing is running.
        LibXrayBridge.stopXray()

        stateLock.lock()
        xrayStarted = false
        hevTunnel = nil
        stateLock.unlock()

        completionHandler()
    }

    override func wake() {
        super.wake()
        guard isXrayStarted() else { return }
        // With libxray.conntrack=true Xray closes tracked outbound TCP connections;
        // transports reconnect through the new network path.
        DispatchQueue.global(qos: .utility).async {
            do {
                try LibXrayBridge.resetConnections()
            } catch {
                CoreLog.appendHeader("resetConnections после пробуждения: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Startup

    private func runStart(completionHandler: @escaping (Error?) -> Void) {
        // Do not clear `stopping` here: stopTunnel() may already have been called
        // between startTunnel() and this block running on workQueue.
        stateLock.lock()
        xrayStarted = false
        hevTunnel = nil
        activeProfileID = nil
        sessionStartedAt = nil
        stateLock.unlock()

        RuntimeErrorFile.clear()
        redirectStandardStreamsToCoreLog()
        CoreLog.appendHeader("startTunnel")

        if isStopping() {
            completionHandler(nil)
            return
        }

        do {
            let prepared = try prepareStart()
            if isStopping() {
                completionHandler(nil)
                return
            }

            // LibXray `runXray`: enable conntrack via env.libxray.conntrack before the
            // first (and only) runXray call in this process.
            if !prepared.adaptedConfig.balancerTags.isEmpty {
                CoreLog.appendHeader(
                    "Балансировщики конфигурации: \(prepared.adaptedConfig.balancerTags.joined(separator: ", "))"
                )
            }
            for warning in prepared.adaptedConfig.warnings {
                CoreLog.appendHeader("Предупреждение адаптера: \(warning)")
            }

            try LibXrayBridge.runXray(configJSON: prepared.adaptedConfig.runtimeJSON)
            markXrayStarted()
            CoreLog.appendHeader("Xray-core запущен: \(prepared.remarks)")

            if isStopping() {
                LibXrayBridge.stopXray()
                markXrayStopped()
                completionHandler(nil)
                return
            }

            try applyTunnelNetworkSettings()

            if isStopping() {
                LibXrayBridge.stopXray()
                markXrayStopped()
                completionHandler(nil)
                return
            }

            guard let tunFD = tunFileDescriptor() else {
                throw PacketTunnelError.tunDescriptorUnavailable
            }

            let hev = HevTunnel()
            hev.onUnexpectedExit = { [weak self] code in
                self?.hevDidExit(code: code)
            }

            stateLock.lock()
            hevTunnel = hev
            activeProfileID = prepared.profileID
            sessionStartedAt = Date()
            stateLock.unlock()

            CoreLog.appendHeader(
                "HevSocks5Tunnel запускается: tun fd=\(tunFD), socks5=\(AppConfig.socksHost):\(AppConfig.socksPort)"
            )
            hev.start(tunFD: tunFD)

            // Close the race where stopTunnel arrived just before hevTunnel was stored.
            if isStopping() {
                hev.stop()
                LibXrayBridge.stopXray()
                markXrayStopped()
                completionHandler(nil)
                return
            }

            CoreLog.appendHeader("startTunnel: туннель запущен")
            completionHandler(nil)
        } catch {
            failStart(error, completionHandler: completionHandler)
        }
    }

    private struct PreparedStart {
        let profileID: String
        let remarks: String
        let adaptedConfig: AdaptedXrayConfig
    }

    private func prepareStart() throws -> PreparedStart {
        let store = SubscriptionStore.shared
        let state = try store.loadState()

        guard let subscriptionID = state.activeSubscriptionID,
              let profileID = state.activeProfileID else {
            throw PacketTunnelError.noActiveProfile
        }

        let rawProfile: Data
        do {
            rawProfile = try store.loadRawProfile(subscriptionID: subscriptionID, profileID: profileID)
        } catch {
            throw PacketTunnelError.profileUnreadable(error.localizedDescription)
        }

        // Copy the lite geoip.dat / geosite.dat from the extension bundle into the
        // App Group and point Xray-core to that directory before config parsing.
        let assetsDirectory = try GeoAssets.installIfNeeded()
        _ = setenv("xray.location.asset", assetsDirectory.path, 1)

        let adapted = try RuntimeConfigBuilder.build(rawProfile: rawProfile)
        try RuntimeConfigBuilder.writeRuntimeConfig(adapted)

        let index = (try? store.loadIndex(subscriptionID: subscriptionID)) ?? []
        let remarks = index.first(where: { $0.id == profileID })?.remarks ?? "Профиль \(profileID)"

        return PreparedStart(profileID: profileID, remarks: remarks, adaptedConfig: adapted)
    }

    private func failStart(_ error: Error, completionHandler: @escaping (Error?) -> Void) {
        let message = error.localizedDescription
        CoreLog.appendHeader("startTunnel failed: \(message)")
        RuntimeErrorFile.write(message)

        stateLock.lock()
        let hev = hevTunnel
        stateLock.unlock()

        hev?.stop()
        LibXrayBridge.stopXray()

        stateLock.lock()
        xrayStarted = false
        hevTunnel = nil
        stateLock.unlock()

        completionHandler(error)
    }

    // MARK: - TUN setup

    private func applyTunnelNetworkSettings() throws {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: AppConfig.tunnelRemoteAddress)

        let ipv4 = NEIPv4Settings(
            addresses: [AppConfig.tunnelIPv4Address],
            subnetMasks: [AppConfig.tunnelIPv4SubnetMask]
        )
        ipv4.includedRoutes = [NEIPv4Route.default()]
        ipv4.excludedRoutes = []
        settings.ipv4Settings = ipv4

        let ipv6 = NEIPv6Settings(
            addresses: [AppConfig.tunnelIPv6Address],
            networkPrefixLengths: [NSNumber(value: AppConfig.tunnelIPv6PrefixLength)]
        )
        ipv6.includedRoutes = [NEIPv6Route.default()]
        ipv6.excludedRoutes = []
        settings.ipv6Settings = ipv6

        settings.dnsSettings = NEDNSSettings(servers: AppConfig.tunnelDNSServers)
        settings.mtu = NSNumber(value: AppConfig.tunnelMTU)

        let semaphore = DispatchSemaphore(value: 0)
        var settingsError: Error?

        setTunnelNetworkSettings(settings) { error in
            settingsError = error
            semaphore.signal()
        }

        if semaphore.wait(timeout: .now() + 20) == .timedOut {
            throw PacketTunnelError.tunnelSettingsTimedOut
        }
        if let settingsError {
            throw PacketTunnelError.tunnelSettingsFailed(settingsError.localizedDescription)
        }
    }

    /// NEPacketTunnelProvider does not expose the utun file descriptor publicly.
    ///
    /// On iOS 16+ `packetFlow.value(forKeyPath: "socket.fileDescriptor")` can return nil,
    /// so fall back to the WireGuard approach: scan open descriptors for the kernel
    /// control socket bound to `com.apple.net.utun_control`. The scan only matches
    /// `AF_SYSTEM` sockets whose kernel-control id is the utun control id, so ordinary
    /// TCP/UDP descriptors (Xray, stderr, etc.) are skipped.
    private func tunFileDescriptor() -> Int32? {
        if let fd = kvcTunFileDescriptor() {
            return fd
        }
        if let fd = scanUtunFileDescriptor() {
            CoreLog.appendHeader("TUN fd получен через скан utun-сокета: fd=\(fd)")
            return fd
        }
        CoreLog.appendHeader("TUN fd не найден: KVC вернул nil, скан utun-сокета без результата")
        return nil
    }

    private func kvcTunFileDescriptor() -> Int32? {
        let value = packetFlow.value(forKeyPath: "socket.fileDescriptor")
        if let number = value as? NSNumber {
            return number.int32Value
        }
        if let fd = value as? Int32 {
            return fd
        }
        if let fd = value as? Int {
            return Int32(fd)
        }
        return nil
    }

    private func scanUtunFileDescriptor() -> Int32? {
        var ctlInfo = ctl_info()
        withUnsafeMutablePointer(to: &ctlInfo.ctl_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: $0.pointee)) {
                _ = strcpy($0, "com.apple.net.utun_control")
            }
        }

        for fd: Int32 in 0...1024 {
            var addr = sockaddr_ctl()
            var length = socklen_t(MemoryLayout.size(ofValue: addr))
            let result = withUnsafeMutablePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    getpeername(fd, $0, &length)
                }
            }
            if result != 0 || addr.sc_family != AF_SYSTEM {
                continue
            }
            if ctlInfo.ctl_id == 0 {
                if ioctl(fd, CTLIOCGINFO, &ctlInfo) != 0 {
                    continue
                }
            }
            if addr.sc_id == ctlInfo.ctl_id {
                return fd
            }
        }
        return nil
    }

    // MARK: - Logging

    /// Redirects stdout/stderr of this process into `<AppGroup>/runtime/core.log`.
    /// Xray-core is configured with loglevel "warning" and access log "none", so the
    /// file only receives warnings/errors. O_APPEND lets headers and Xray writes share
    /// the file safely.
    private func redirectStandardStreamsToCoreLog() {
        guard let logURL = try? CoreLog.url() else { return }
        try? FileManager.default.createDirectory(
            at: logURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let fd = open(logURL.path, O_WRONLY | O_CREAT | O_TRUNC | O_APPEND, mode_t(0o644))
        guard fd >= 0 else { return }

        _ = dup2(fd, STDOUT_FILENO)
        _ = dup2(fd, STDERR_FILENO)
        if fd > STDERR_FILENO {
            close(fd)
        }
        setvbuf(stdout, nil, _IONBF, 0)
        setvbuf(stderr, nil, _IONBF, 0)
    }

    // MARK: - App <-> Extension messages

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        let command = String(decoding: messageData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        switch command {
        case TunnelMessage.stats:
            completionHandler?(makeStatsData())

        case TunnelMessage.resetConnections:
            DispatchQueue.global(qos: .utility).async { [weak self] in
                var ok = false
                if self?.isXrayStarted() == true {
                    do {
                        try LibXrayBridge.resetConnections()
                        ok = true
                    } catch {
                        CoreLog.appendHeader("resetConnections: \(error.localizedDescription)")
                    }
                }
                let reply = try? JSONSerialization.data(withJSONObject: ["ok": ok])
                completionHandler?(reply)
            }

        default:
            completionHandler?(nil)
        }
    }

    private func makeStatsData() -> Data? {
        stateLock.lock()
        let hev = hevTunnel
        let profileID = activeProfileID
        let startedAt = sessionStartedAt
        stateLock.unlock()

        let counters = hev?.counters() ?? .zero
        let snapshot = TunnelStats(
            uploadBytes: Int64(counters.txBytes),
            downloadBytes: Int64(counters.rxBytes),
            xrayRunning: LibXrayBridge.xrayState(),
            profileID: profileID,
            startedAt: startedAt,
            sampledAt: Date()
        )
        return try? TunnelCoding.encode(snapshot)
    }

    // MARK: - Failure handling

    private func hevDidExit(code: Int32) {
        guard !isStopping() else { return }

        let message = code == 0
            ? "Туннель HevSocks5Tunnel неожиданно остановился"
            : "Туннель HevSocks5Tunnel завершился с кодом \(code)"
        CoreLog.appendHeader(message)
        RuntimeErrorFile.write(message)

        LibXrayBridge.stopXray()

        stateLock.lock()
        xrayStarted = false
        stateLock.unlock()

        let error = NSError(
            domain: "Pereval.PacketTunnel",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
        cancelTunnelWithError(error)
    }

    // MARK: - State helpers

    private func markXrayStarted() {
        stateLock.lock()
        xrayStarted = true
        stateLock.unlock()
    }

    private func markXrayStopped() {
        stateLock.lock()
        xrayStarted = false
        stateLock.unlock()
    }

    private func isXrayStarted() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return xrayStarted
    }

    private func isStopping() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return stopping
    }
}
