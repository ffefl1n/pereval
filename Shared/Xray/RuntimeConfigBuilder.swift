import Foundation

/// Builds and stores the single runtime Xray config that is handed to LibXray.
///
/// The same code path is used by the app (diagnostics preview) and by the
/// PacketTunnel extension (actual start), so the JSON shown in diagnostics is
/// exactly what the core receives.
enum RuntimeConfigBuilder {
    /// App Group directory that contains the lite geoip.dat / geosite.dat.
    static func assetDirectory() throws -> URL {
        try AppGroup.directory("assets")
    }

    static func runtimeConfigURL() throws -> URL {
        try AppGroup.fileURL("runtime", "xray-config.json")
    }

    /// Adapts one raw subscription profile for the tunnel runtime.
    static func build(rawProfile: Data) throws -> AdaptedXrayConfig {
        let assets = try assetDirectory()
        return try XrayConfigAdapter.adapt(rawProfile: rawProfile, assetDirectory: assets.path)
    }

    /// Persists the compact runtime config for the diagnostics screen.
    static func writeRuntimeConfig(_ config: AdaptedXrayConfig) throws {
        let url = try runtimeConfigURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(config.runtimeJSON.utf8).write(to: url, options: .atomic)
    }
}
