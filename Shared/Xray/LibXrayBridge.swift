import Foundation
import LibXray

enum LibXrayError: LocalizedError {
    case requestEncoding(String)
    case emptyResponse(String)
    case invalidResponse(String)
    case core(String)

    var errorDescription: String? {
        switch self {
        case .requestEncoding(let detail):
            return "LibXray: не удалось сериализовать запрос (\(detail))"
        case .emptyResponse(let method):
            return "LibXray: пустой ответ на метод \(method)"
        case .invalidResponse(let detail):
            return "LibXray: некорректный ответ (\(detail))"
        case .core(let message):
            return "LibXray: \(message)"
        }
    }
}

struct LibXrayPingResult: Sendable {
    let success: Bool
    let delayMilliseconds: Int64
    let error: String?
}

/// Swift facade over the LibXray C API (LibXray.xcframework, module `LibXray`).
///
/// LibXray v26 exposes a single JSON entrypoint:
///
///     char *CGoInvoke(char *requestJSON);
///     void  CGoFree(char *value);
///
/// Request:  {"apiVersion": 3, "method": "...", "payload": {...}}
/// Response: {"success": true, "data": ..., "error": ""}
///
/// All calls are serialized through `callQueue`: the Go core keeps process-wide state
/// and must not be invoked concurrently.
enum LibXrayBridge {
    static let apiVersion = 3
    private static let callQueue = DispatchQueue(label: "com.ffeflin.pereval.libxray.invoke")

    // MARK: - Low level

    static func invoke(method: String, payload: [String: Any]? = nil) throws -> Any? {
        var request: [String: Any] = [
            "apiVersion": apiVersion,
            "method": method
        ]
        if let payload {
            request["payload"] = payload
        }

        let requestData: Data
        do {
            requestData = try JSONSerialization.data(withJSONObject: request)
        } catch {
            throw LibXrayError.requestEncoding(error.localizedDescription)
        }
        let requestString = String(decoding: requestData, as: UTF8.self)

        return try callQueue.sync { () -> Any? in
            let responsePointer: UnsafeMutablePointer<CChar>? = requestString.withCString { pointer in
                CGoInvoke(UnsafeMutablePointer(mutating: pointer))
            }
            guard let responsePointer else {
                throw LibXrayError.emptyResponse(method)
            }
            defer { CGoFree(responsePointer) }

            let responseString = String(cString: responsePointer)
            guard let data = responseString.data(using: .utf8) else {
                throw LibXrayError.invalidResponse("ответ не является UTF-8")
            }
            let parsed: Any
            do {
                parsed = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            } catch {
                throw LibXrayError.invalidResponse("JSON: \(error.localizedDescription)")
            }
            guard let envelope = parsed as? [String: Any] else {
                throw LibXrayError.invalidResponse("ожидался объект-конверт {success, data, error}")
            }
            let success = boolValue(envelope["success"])
            if !success {
                let rawMessage = (envelope["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                throw LibXrayError.core(rawMessage.isEmpty ? "неизвестная ошибка ядра" : rawMessage)
            }
            return envelope["data"]
        }
    }

    // MARK: - Methods

    /// Starts Xray-core with the given JSON config. Blocking, but returns right after start.
    static func runXray(configJSON: String) throws {
        _ = try invoke(method: "runXray", payload: ["xrayJson": configJSON])
    }

    static func stopXray() {
        _ = try? invoke(method: "stopXray")
    }

    static func testXray(configJSON: String) throws {
        _ = try invoke(method: "testXray", payload: ["xrayJson": configJSON])
    }

    static func xrayState() -> Bool {
        guard let result = try? invoke(method: "getXrayState"),
              let data = result as? [String: Any] else {
            return false
        }
        return boolValue(data["running"])
    }

    static func xrayVersion() -> String {
        guard let result = try? invoke(method: "xrayVersion"),
              let data = result as? [String: Any],
              let version = data["version"] as? String,
              !version.isEmpty else {
            return "неизвестно"
        }
        return version
    }

    /// Closes tracked outbound TCP connections (requires `libxray.conntrack = "true"` env).
    static func resetConnections(keepLocalAddresses: [String] = []) throws {
        var payload: [String: Any] = [:]
        if !keepLocalAddresses.isEmpty {
            payload["keepLocalAddrs"] = keepLocalAddresses
        }
        _ = try invoke(method: "resetConnections", payload: payload.isEmpty ? nil : payload)
    }

    /// URL ping through specific Xray outbounds (LibXray `pingBatch`).
    /// LibXray supports at most 5 configs per call — chunk larger lists on the caller side.
    static func pingBatch(
        items: [(xrayJSON: String, outboundTag: String?)],
        timeoutSeconds: Int,
        url: String,
        warm: Bool = false
    ) throws -> [LibXrayPingResult] {
        guard !items.isEmpty else { return [] }

        let configs: [[String: Any]] = items.map { item in
            var entry: [String: Any] = ["xrayJson": item.xrayJSON]
            if let tag = item.outboundTag, !tag.isEmpty {
                entry["outboundTag"] = tag
            }
            return entry
        }
        let payload: [String: Any] = [
            "configs": configs,
            "timeout": max(1, timeoutSeconds),
            "url": url,
            "warm": warm
        ]

        guard let data = try invoke(method: "pingBatch", payload: payload) as? [String: Any],
              let rawResults = data["results"] as? [[String: Any]] else {
            throw LibXrayError.invalidResponse("pingBatch: в ответе отсутствует массив results")
        }

        return rawResults.map { raw in
            let success = boolValue(raw["success"])
            let delay = int64Value(raw["delay"])
            return LibXrayPingResult(success: success, delayMilliseconds: delay, error: raw["error"] as? String)
        }
    }

    // MARK: - JSON helpers

    private static func boolValue(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let bool = value as? Bool { return bool }
        return false
    }

    private static func int64Value(_ value: Any?) -> Int64 {
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) ?? 0 }
        return 0
    }
}
