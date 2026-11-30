import Foundation

public final class ConfigService {
    private static let maxRecentPrefixes = 15

    public let dataDirectory: URL
    public let configFileURL: URL
    public let menuSnapshotFileURL: URL

    public init(dataDirectory: URL = SharedPaths.appSupportDirectory) {
        self.dataDirectory = dataDirectory
        self.configFileURL = dataDirectory.appendingPathComponent("config.json")
        self.menuSnapshotFileURL = dataDirectory.appendingPathComponent("menu.json")
    }

    public func load() -> AppConfig {
        let fm = FileManager.default
        if !fm.fileExists(atPath: configFileURL.path) {
            let defaults = DefaultConfigFactory.createDefault()
            try? save(defaults)
            return defaults
        }

        do {
            let data = try Data(contentsOf: configFileURL)
            var loaded = try JSONDecoder().decode(AppConfig.self, from: data)
            if loaded.rootMenuTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                loaded.rootMenuTitle = "Zquick"
            }
            if !fm.fileExists(atPath: menuSnapshotFileURL.path) {
                try? writeMenuSnapshot(loaded)
            }
            return loaded
        } catch {
            return DefaultConfigFactory.createDefault()
        }
    }

    public func save(_ config: AppConfig) throws {
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try writeAtomic(data: data, to: configFileURL)
        try writeMenuSnapshot(config)
    }

    public func writeMenuSnapshot(_ config: AppConfig) throws {
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        let snapshot = MenuSnapshot.fromConfig(config)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(snapshot)
        try writeAtomic(data: data, to: menuSnapshotFileURL)
    }

    public func recordRecentPrefix(_ config: inout AppConfig, prefix: String) {
        guard !prefix.isEmpty else { return }
        config.recentPrefixes.removeAll { $0 == prefix }
        config.recentPrefixes.insert(prefix, at: 0)
        if config.recentPrefixes.count > Self.maxRecentPrefixes {
            config.recentPrefixes = Array(config.recentPrefixes.prefix(Self.maxRecentPrefixes))
        }
        try? save(config)
    }

    private func writeAtomic(data: Data, to destination: URL) throws {
        let fm = FileManager.default
        let tempURL = destination.appendingPathExtension("tmp.\(UUID().uuidString)")
        try data.write(to: tempURL, options: .atomic)
        if fm.fileExists(atPath: destination.path) {
            _ = try? fm.replaceItemAt(destination, withItemAt: tempURL)
        } else {
            try fm.moveItem(at: tempURL, to: destination)
        }
        if fm.fileExists(atPath: tempURL.path) {
            try? fm.removeItem(at: tempURL)
        }
    }
}
