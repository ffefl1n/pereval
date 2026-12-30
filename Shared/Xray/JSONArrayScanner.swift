import Foundation

enum JSONArrayScannerError: LocalizedError {
    case emptyBody
    case notJSONArray(String)
    case malformed(detail: String, offset: Int)
    case elementNotObject(Int)

    var errorDescription: String? {
        switch self {
        case .emptyBody:
            return "Пустой ответ сервера подписки"
        case .notJSONArray(let detail):
            return "Ответ подписки не является JSON-массивом конфигураций Xray (Happ / v2rayN JSON Subscription): \(detail)"
        case .malformed(let detail, let offset):
            return "Ошибка разбора JSON-массива подписки на смещении \(offset): \(detail)"
        case .elementNotObject(let index):
            return "Элемент №\(index + 1) подписки не является JSON-объектом. Ожидается JSON-массив готовых конфигураций Xray."
        }
    }
}

/// Streaming scanner for a top-level JSON array.
///
/// The subscription response is a `[XrayProfile]` array where each element is a complete
/// Xray configuration (tens of kilobytes). Instead of decoding the whole array into
/// Swift objects (which would keep every config in memory at once), the scanner walks
/// the raw bytes, finds object boundaries at nesting depth 0 and hands out a zero-copy
/// `Data` slice per element. The caller parses only the lightweight metadata fields
/// (`remarks`, `meta.serverDescription`) and writes the raw slice to disk untouched.
enum JSONArrayScanner {
    /// Calls `body(slice, index)` for every top-level element of the JSON array in `data`.
    /// The slice shares storage with `data` and must not outlive the callback.
    static func forEachElement(in data: Data, _ body: (Data, Int) throws -> Void) throws {
        let total = data.count
        guard total > 0 else { throw JSONArrayScannerError.emptyBody }

        let base = data.startIndex
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var index = 0

            func byte(at offset: Int) -> UInt8 { raw[offset] }
            func isWhitespace(_ value: UInt8) -> Bool {
                value == 0x20 || value == 0x09 || value == 0x0A || value == 0x0D
            }
            func skipWhitespace() {
                while index < total, isWhitespace(byte(at: index)) {
                    index += 1
                }
            }

            // Skip UTF-8 BOM if present.
            if total >= 3, byte(at: 0) == 0xEF, byte(at: 1) == 0xBB, byte(at: 2) == 0xBF {
                index = 3
            }

            skipWhitespace()
            guard index < total else { throw JSONArrayScannerError.emptyBody }
            guard byte(at: index) == 0x5B else { // '['
                let preview = String(decoding: raw.prefix(64), as: UTF8.self)
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\r", with: " ")
                throw JSONArrayScannerError.notJSONArray("ожидался символ '[', а ответ начинается с: «\(preview)…»")
            }
            index += 1

            skipWhitespace()
            if index < total, byte(at: index) == 0x5D { // ']'
                index += 1
                skipWhitespace()
                guard index == total else {
                    throw JSONArrayScannerError.malformed(detail: "лишние данные после закрывающей ']'", offset: index)
                }
                return
            }

            var elementIndex = 0
            while true {
                skipWhitespace()
                guard index < total else {
                    throw JSONArrayScannerError.malformed(detail: "неожиданный конец JSON-массива", offset: index)
                }
                guard byte(at: index) == 0x7B else { // '{'
                    throw JSONArrayScannerError.elementNotObject(elementIndex)
                }

                let elementStart = index
                var depth = 0
                var inString = false
                var escaped = false
                var finished = false

                while index < total {
                    let current = byte(at: index)
                    if inString {
                        if escaped {
                            escaped = false
                        } else if current == 0x5C { // '\'
                            escaped = true
                        } else if current == 0x22 { // '"'
                            inString = false
                        }
                    } else {
                        switch current {
                        case 0x22: // '"'
                            inString = true
                        case 0x7B, 0x5B: // '{' '['
                            depth += 1
                        case 0x7D, 0x5D: // '}' ']'
                            depth -= 1
                            if depth == 0 {
                                index += 1
                                finished = true
                            }
                        default:
                            break
                        }
                    }
                    if finished { break }
                    index += 1
                }

                guard finished, depth == 0 else {
                    throw JSONArrayScannerError.malformed(detail: "незакрытый объект конфигурации", offset: elementStart)
                }

                let slice = data[(base + elementStart)..<(base + index)]
                try body(slice, elementIndex)
                elementIndex += 1

                skipWhitespace()
                guard index < total else {
                    throw JSONArrayScannerError.malformed(detail: "неожиданный конец JSON-массива после элемента", offset: index)
                }

                let next = byte(at: index)
                if next == 0x2C { // ','
                    index += 1
                    continue
                } else if next == 0x5D { // ']'
                    index += 1
                    skipWhitespace()
                    guard index == total else {
                        throw JSONArrayScannerError.malformed(detail: "лишние данные после закрывающей ']'", offset: index)
                    }
                    return
                } else {
                    throw JSONArrayScannerError.malformed(detail: "ожидалась ',' или ']'", offset: index)
                }
            }
        }
    }
}
