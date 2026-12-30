import Foundation

/// Access to the core stderr log of the PacketTunnel extension
/// (`<AppGroup>/runtime/core.log`).
///
/// Before starting Xray the extension redirects its stderr (fd 2) into this file
/// (`open(O_TRUNC)` + `dup2`), so Xray's `log.loglevel = "warning"` output and any
/// Go runtime messages land here. The app only ever reads the tail of the file.
enum CoreLog {
    static func url() throws -> URL {
        try AppGroup.fileURL("runtime", "core.log")
    }

    /// Appends a session header line. Called by the extension through the same file.
    static func appendHeader(_ text: String) {
        guard let url = try? url() else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let line = "\n=== \(ISO8601DateFormatter().string(from: Date())) \(text) ===\n"
        guard let data = line.data(using: .utf8) else { return }

        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Returns up to the last `maxBytes` of the log as UTF-8 text.
    static func tail(maxBytes: Int = 48 * 1024) -> String {
        guard let url = try? url(), let data = readTail(of: url, maxBytes: maxBytes) else {
            return ""
        }
        var bytes = [UInt8](data)
        // Drop leading UTF-8 continuation bytes of a possibly cut multi-byte sequence.
        var drop = 0
        while drop < bytes.count, (bytes[drop] & 0xC0) == 0x80 {
            drop += 1
        }
        if drop > 0 {
            bytes.removeFirst(drop)
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func sizeBytes() -> Int64 {
        guard let url = try? url(),
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else {
            return 0
        }
        return size.int64Value
    }

    static func remove() {
        guard let url = try? url() else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private static func readTail(of url: URL, maxBytes: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        guard let end = try? handle.seekToEnd() else { return nil }
        let length = min(UInt64(maxBytes), end)
        guard length > 0 else { return Data() }

        do {
            try handle.seek(toOffset: end - length)
            return try handle.read(upToCount: Int(length)) ?? Data()
        } catch {
            return nil
        }
    }
}

/// Last tunnel start error written by the extension (`runtime/last-error.txt`).
/// The system does not hand the provider's `completionHandler(error)` back to the app,
/// so the extension persists the message here for the UI.
enum RuntimeErrorFile {
    static func url() throws -> URL {
        try AppGroup.fileURL("runtime", "last-error.txt")
    }

    static func write(_ message: String) {
        guard let url = try? url() else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(message.utf8).write(to: url, options: .atomic)
    }

    static func read() -> String? {
        guard let url = try? url(), let data = try? Data(contentsOf: url) else { return nil }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    static func clear() {
        guard let url = try? url() else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
