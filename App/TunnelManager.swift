import Foundation
@preconcurrency import NetworkExtension

enum TunnelManagerError: LocalizedError {
    case notConfigured
    case disabled
    case providerSessionUnavailable
    case messageTimedOut

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "VPN-профиль ещё не создан. Попробуйте подключиться ещё раз."
        case .disabled:
            return "VPN-профиль отключён в настройках. Включите его в Настройках → VPN и повторите попытку."
        case .providerSessionUnavailable:
            return "Соединение с расширением PacketTunnel недоступно (NETunnelProviderSession не создан)."
        case .messageTimedOut:
            return "Расширение PacketTunnel не ответило на запрос вовремя."
        }
    }
}

/// Owns the single `NETunnelProviderManager` configured for the PacketTunnel extension
/// and wraps its callback-based API into async/await helpers.
@MainActor
final class TunnelManager {
    private(set) var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?

    /// Called on the main actor whenever `NEVPNStatus` changes.
    var onStatusChange: ((NEVPNStatus) -> Void)?

    var currentStatus: NEVPNStatus {
        manager?.connection.status ?? .invalid
    }

    var connectedDate: Date? {
        manager?.connection.connectedDate
    }

    /// Loads the saved VPN configuration (or creates it on first launch) and makes sure
    /// it points to our PacketTunnel bundle identifier and is enabled.
    @discardableResult
    func loadOrCreate() async throws -> NETunnelProviderManager {
        let managers = try await NETunnelProviderManager.loadAllFromPreferences()

        if let existing = managers.first(where: isOurs) {
            if !existing.isEnabled {
                existing.isEnabled = true
                existing.isOnDemandEnabled = false
                try await existing.saveToPreferences()
                try await existing.loadFromPreferences()
            }
            manager = existing
            attachObserver(to: existing.connection)
            onStatusChange?(existing.connection.status)
            return existing
        }

        let created = NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = AppConfig.tunnelBundleIdentifier
        proto.serverAddress = "Pereval"
        proto.providerConfiguration = ["appGroup": AppConfig.appGroupIdentifier]
        created.protocolConfiguration = proto
        created.localizedDescription = "Pereval"
        created.isEnabled = true
        created.isOnDemandEnabled = false

        // A second load after save is required on iOS: the connection object of a freshly
        // created manager is not usable until the configuration has been reloaded.
        try await created.saveToPreferences()
        try await created.loadFromPreferences()

        manager = created
        attachObserver(to: created.connection)
        onStatusChange?(created.connection.status)
        return created
    }

    func start() throws {
        guard let manager else { throw TunnelManagerError.notConfigured }
        guard manager.isEnabled else { throw TunnelManagerError.disabled }
        try manager.connection.startVPNTunnel()
    }

    func stop() {
        manager?.connection.stopVPNTunnel()
    }

    /// Sends a message to `PacketTunnelProvider.handleAppMessage` and returns its reply.
    func sendMessage(_ message: String) async throws -> Data? {
        guard let manager else { throw TunnelManagerError.notConfigured }
        guard let session = manager.connection as? NETunnelProviderSession else {
            throw TunnelManagerError.providerSessionUnavailable
        }
        let payload = Data(message.utf8)

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data?, Error>) in
            // The system does not guarantee that the reply block is called when the
            // extension is tearing down or busy, so bound the wait with a timeout.
            let gate = OnceGate()
            let timeout = DispatchWorkItem {
                guard gate.close() else { return }
                continuation.resume(throwing: TunnelManagerError.messageTimedOut)
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3, execute: timeout)

            do {
                try session.sendProviderMessage(payload) { response in
                    guard gate.close() else { return }
                    timeout.cancel()
                    continuation.resume(returning: response)
                }
            } catch {
                guard gate.close() else { return }
                timeout.cancel()
                continuation.resume(throwing: error)
            }
        }
    }

    private func isOurs(_ candidate: NETunnelProviderManager) -> Bool {
        guard let proto = candidate.protocolConfiguration as? NETunnelProviderProtocol else {
            return false
        }
        return proto.providerBundleIdentifier == AppConfig.tunnelBundleIdentifier
    }

    private func attachObserver(to connection: NEVPNConnection) {
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: connection,
            queue: .main
        ) { [weak self] _ in
            let status = connection.status
            Task { @MainActor [weak self] in
                self?.onStatusChange?(status)
            }
        }
    }
}
