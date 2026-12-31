import Foundation
import Network

/// Small single-shot gate used to make sure a continuation is resumed exactly once.
final class OnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var closed = false

    /// Returns `true` for the first caller only.
    func close() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if closed { return false }
        closed = true
        return true
    }
}

/// Latency checks for subscription locations:
///   1. URL ping through the real Xray outbound via LibXray `pingBatch` (runs in the app
///      process, so it works even while the tunnel extension is running).
///   2. TCP connect fallback to the first server endpoint of the configuration.
final class LatencyService: @unchecked Sendable {
    struct PingTarget: Sendable {
        let id: String
        let rawJSON: Data
    }

    private let store: SubscriptionStore
    private let tcpTimeout: TimeInterval

    init(store: SubscriptionStore = .shared, tcpTimeout: TimeInterval = 4) {
        self.store = store
        self.tcpTimeout = tcpTimeout
    }

    /// Blocking URL ping for up to 5 targets (LibXray `pingBatch` limit). Call from a
    /// background thread. Each target must use a concrete proxy outbound tag.
    func pingURL(items: [PingTarget], url: String, timeoutSeconds: Int) -> [String: PingOutcome] {
        guard !items.isEmpty else { return [:] }

        var results: [String: PingOutcome] = [:]
        var batch: [(id: String, rawJSON: String, tag: String)] = []

        for item in items {
            guard let tag = ProfileEndpointExtractor.preferredOutboundTag(rawJSON: item.rawJSON) else {
                results[item.id] = .failure("в конфигурации нет подходящего proxy-outbound для проверки")
                continue
            }
            let rawJSON = XrayConfigAdapter.libXrayCompatibleJSON(item.rawJSON)
                ?? String(decoding: item.rawJSON, as: UTF8.self)
            batch.append((item.id, rawJSON, tag))
        }
        guard !batch.isEmpty else { return results }

        let payload = batch.map { (xrayJSON: $0.rawJSON, outboundTag: Optional($0.tag)) }
        do {
            let pingResults = try LibXrayBridge.pingBatch(
                items: payload,
                timeoutSeconds: timeoutSeconds,
                url: url
            )
            for (offset, item) in batch.enumerated() {
                guard offset < pingResults.count else {
                    results[item.id] = .failure("ядро не вернуло результат проверки")
                    continue
                }
                let result = pingResults[offset]
                if result.success {
                    results[item.id] = .url(Int(max(1, result.delayMilliseconds)))
                } else {
                    results[item.id] = .failure(result.error ?? "таймаут")
                }
            }
        } catch {
            for item in batch {
                results[item.id] = .failure(error.localizedDescription)
            }
        }
        return results
    }

    /// Direct TCP connect measurement using Network.framework.
    func tcpPing(host: String, port: Int) async -> PingOutcome {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), port > 0, port <= 65535 else {
            return .failure("некорректный порт \(port)")
        }
        guard !host.isEmpty else {
            return .failure("некорректный адрес сервера")
        }

        return await withCheckedContinuation { (continuation: CheckedContinuation<PingOutcome, Never>) in
            let queue = DispatchQueue(label: "com.ffeflin.pereval.tcp-ping")
            let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let gate = OnceGate()
            let startedAt = DispatchTime.now().uptimeNanoseconds
            let timeout = tcpTimeout

            func finish(_ outcome: PingOutcome) {
                guard gate.close() else { return }
                connection.cancel()
                continuation.resume(returning: outcome)
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let elapsedNanoseconds = DispatchTime.now().uptimeNanoseconds - startedAt
                    let milliseconds = Int(max(1, elapsedNanoseconds / 1_000_000))
                    finish(.tcp(milliseconds))
                case .failed(let error):
                    finish(.failure(error.localizedDescription))
                case .waiting(let error):
                    finish(.failure("недоступно: \(error.localizedDescription)"))
                case .cancelled:
                    finish(.failure("соединение отменено"))
                default:
                    break
                }
            }

            queue.asyncAfter(deadline: .now() + timeout) {
                finish(.failure("таймаут \(Int(timeout)) с"))
            }
            connection.start(queue: queue)
        }
    }

    /// Convenience: endpoint of the first proxy outbound in the raw config.
    func endpoint(rawJSON: Data) -> ProfileEndpointExtractor.Endpoint? {
        ProfileEndpointExtractor.endpoint(rawJSON: rawJSON)
    }
}
