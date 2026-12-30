import Foundation

enum GeoAssetsError: LocalizedError {
    case missingBundledAsset(String)

    var errorDescription: String? {
        switch self {
        case .missingBundledAsset(let name):
            return "В бандле расширения отсутствует облегчённый geo-файл \(name). Он должен собираться скриптом Scripts/build_geo.sh перед сборкой."
        }
    }
}

/// Copies the lite geoip.dat / geosite.dat from the extension bundle into the App Group.
/// Xray-core reads them from the directory pointed to by `xray.location.asset`.
enum GeoAssets {
    static let fileNames = ["geoip.dat", "geosite.dat"]

    @discardableResult
    static func installIfNeeded() throws -> URL {
        let fileManager = FileManager.default
        let destinationDirectory = try AppGroup.directory("assets")

        for fileName in fileNames {
            let baseName = (fileName as NSString).deletingPathExtension
            // XcodeGen adds Resources/Geo as a group, so the files normally sit at the
            // bundle root. The subdirectory lookups cover folder-reference layouts.
            guard let source = Bundle.main.url(forResource: baseName, withExtension: "dat")
                ?? Bundle.main.url(forResource: baseName, withExtension: "dat", subdirectory: "Geo")
                ?? Bundle.main.url(forResource: baseName, withExtension: "dat", subdirectory: "Resources/Geo") else {
                throw GeoAssetsError.missingBundledAsset(fileName)
            }

            let destination = destinationDirectory.appendingPathComponent(fileName)
            let sourceSize = fileSize(at: source)
            let destinationSize = fileSize(at: destination)

            if let sourceSize, let destinationSize, sourceSize == destinationSize, destinationSize > 0 {
                continue
            }

            let temporary = destinationDirectory.appendingPathComponent(".\(fileName).tmp")
            try? fileManager.removeItem(at: temporary)
            try fileManager.copyItem(at: source, to: temporary)
            try? fileManager.removeItem(at: destination)
            try fileManager.moveItem(at: temporary, to: destination)
        }
        return destinationDirectory
    }

    private static func fileSize(at url: URL) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else {
            return nil
        }
        return size.int64Value
    }
}
