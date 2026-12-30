import Foundation

// MARK: - HevSocks5Tunnel C ABI
//
// HevSocks5Tunnel.xcframework is built from heiher/hev-socks5-tunnel by
// Scripts/build_hev.sh. It is a static library; these are the only entry points
// we use. Declaring them with @_silgen_name avoids depending on how the
// generated module map is named across hev releases.
//
//   int  hev_socks5_tunnel_main_from_str(const unsigned char *config_str,
//                                        unsigned int config_len, int tun_fd);
//   void hev_socks5_tunnel_quit(void);
//   void hev_socks5_tunnel_stats(size_t *tx_packets, size_t *tx_bytes,
//                                size_t *rx_packets, size_t *rx_bytes);
//
// size_t is pointer-sized, which Swift imports as Int; the pointers below are
// therefore UnsafeMutablePointer<Int>.

@_silgen_name("hev_socks5_tunnel_main_from_str")
private func hev_socks5_tunnel_main_from_str(
    _ configStr: UnsafePointer<UInt8>?,
    _ configLen: UInt32,
    _ tunFD: Int32
) -> Int32

@_silgen_name("hev_socks5_tunnel_quit")
private func hev_socks5_tunnel_quit()

@_silgen_name("hev_socks5_tunnel_stats")
private func hev_socks5_tunnel_stats(
    _ txPackets: UnsafeMutablePointer<Int>?,
    _ txBytes: UnsafeMutablePointer<Int>?,
    _ rxPackets: UnsafeMutablePointer<Int>?,
    _ rxBytes: UnsafeMutablePointer<Int>?
)

/// Counters reported by hev-socks5-tunnel.
///
/// In hev's terminology `tx` is traffic read from the TUN device (device -> proxy,
/// i.e. upload) and `rx` is traffic written into the TUN device (proxy -> device,
/// i.e. download).
struct HevCounters: Equatable, Sendable {
    var txPackets: Int = 0
    var txBytes: Int = 0
    var rxPackets: Int = 0
    var rxBytes: Int = 0

    static let zero = HevCounters()
}

/// Thin Swift wrapper around the blocking HevSocks5Tunnel C library.
///
/// `start(tunFD:)` returns immediately and runs `hev_socks5_tunnel_main_from_str`
/// on a private serial queue. The C function blocks until `stop()` calls
/// `hev_socks5_tunnel_quit()` or an internal error occurs.
final class HevTunnel {
    /// YAML configuration passed to `hev_socks5_tunnel_main_from_str`.
    /// The tunnel IPv4/IPv6 values must match NEPacketTunnelNetworkSettings.
    static var configurationYAML: String {
        """
        tunnel:
          mtu: \(AppConfig.tunnelMTU)
          ipv4: \(AppConfig.tunnelIPv4Address)
          ipv6: '\(AppConfig.tunnelIPv6Address)'
          icmp: 'off'
        socks5:
          port: \(AppConfig.socksPort)
          address: \(AppConfig.socksHost)
          udp: 'udp'
          pipeline: true
        misc:
          log-level: warn
        """
    }

    private let queue = DispatchQueue(label: "com.ffeflin.pereval.hev-socks5-tunnel", qos: .userInitiated)
    private let lock = NSLock()
    private let exitSemaphore = DispatchSemaphore(value: 0)

    private var started = false
    private var stopRequested = false
    private var exited = false

    /// Called on hev's private queue if the tunnel stops without `stop()` being called.
    var onUnexpectedExit: ((Int32) -> Void)?

    /// Starts the tunnel. Does not block. `onUnexpectedExit` is invoked if hev returns
    /// on its own or fails to initialize (for example, because of an invalid TUN fd).
    func start(tunFD: Int32) {
        lock.lock()
        if started {
            lock.unlock()
            return
        }
        started = true
        lock.unlock()

        let configBytes = Array(Self.configurationYAML.utf8)
        queue.async { [weak self] in
            let code = configBytes.withUnsafeBufferPointer { buffer -> Int32 in
                hev_socks5_tunnel_main_from_str(
                    buffer.baseAddress,
                    UInt32(buffer.count),
                    tunFD
                )
            }
            self?.didExit(code: code)
        }
    }

    /// Stops the tunnel and (by default) waits until the blocking C call has returned,
    /// so a subsequent `start` in the same extension process never overlaps hev globals.
    func stop(waitForExit: Bool = true) {
        lock.lock()
        if !started || exited || stopRequested {
            lock.unlock()
            return
        }
        stopRequested = true
        lock.unlock()

        hev_socks5_tunnel_quit()
        if waitForExit {
            _ = exitSemaphore.wait(timeout: .now() + 3)
        }
    }

    /// Returns the current traffic counters, or zeros when the tunnel is not running.
    func counters() -> HevCounters {
        lock.lock()
        let active = started && !exited && !stopRequested
        lock.unlock()
        guard active else { return .zero }

        var txPackets = 0
        var txBytes = 0
        var rxPackets = 0
        var rxBytes = 0
        hev_socks5_tunnel_stats(&txPackets, &txBytes, &rxPackets, &rxBytes)
        return HevCounters(
            txPackets: txPackets,
            txBytes: txBytes,
            rxPackets: rxPackets,
            rxBytes: rxBytes
        )
    }

    private func didExit(code: Int32) {
        lock.lock()
        exited = true
        let unexpected = !stopRequested
        lock.unlock()

        exitSemaphore.signal()
        if unexpected {
            onUnexpectedExit?(code)
        }
    }
}
