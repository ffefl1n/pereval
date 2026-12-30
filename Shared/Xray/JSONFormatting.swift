import Foundation

enum JSONFormatting {
    /// Pretty-prints a JSON string (sorted keys, unescaped slashes) for the diagnostics screen.
    static func prettyString(from json: String) -> String {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let pretty = try? JSONSerialization.data(
                  withJSONObject: object,
                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ),
              let string = String(data: pretty, encoding: .utf8) else {
            return json
        }
        return string
    }
}
