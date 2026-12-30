import Foundation

enum AppGroupError: LocalizedError {
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let identifier):
            return "Контейнер App Group «\(identifier)» недоступен. Проверьте entitlements и идентификатор группы (он должен совпадать в приложении и расширении)."
        }
    }
}

/// Helpers for the shared App Group container used by both the app and the PacketTunnel extension.
enum AppGroup {
    static var containerURL: URL {
        get throws {
            guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupIdentifier) else {
                throw AppGroupError.unavailable(AppConfig.appGroupIdentifier)
            }
            return url
        }
    }

    /// Returns (and creates if needed) a directory inside the App Group container.
    static func directory(_ components: String...) throws -> URL {
        var url = try containerURL
        for component in components {
            url.appendPathComponent(component, isDirectory: true)
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Returns a file URL inside the App Group container without creating it.
    static func fileURL(_ components: String...) throws -> URL {
        var url = try containerURL
        for (index, component) in components.enumerated() {
            url.appendPathComponent(component, isDirectory: index < components.count - 1)
        }
        return url
    }
}
