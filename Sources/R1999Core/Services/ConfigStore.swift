import Foundation

/// Reads and writes `~/Library/Application Support/R1999Mac/config.plist`
/// (shared 1-to-1 with `shell/shell.m`) and reads `shell-last-run.log`.
public struct ConfigStore: Sendable {
    public let paths: R1999Paths

    public init(paths: R1999Paths = .default) {
        self.paths = paths
    }

    public var configURL: URL { paths.configPlistURL }
    public var logURL: URL { paths.shellLastRunLogURL }

    public var configExists: Bool {
        FileManager.default.fileExists(atPath: configURL.path)
    }

    /// Load `R1999Config` from disk, returning `.default` if no config plist exists yet.
    public func load() throws -> R1999Config {
        guard configExists else {
            return .default
        }
        let data = try Data(contentsOf: configURL)
        let decoder = PropertyListDecoder()
        return try decoder.decode(R1999Config.self, from: data)
    }

    /// Atomically persist `R1999Config` as an XML property list compatible with `shell.m`'s
    /// `+[NSDictionary dictionaryWithContentsOfFile:]`.
    public func save(_ config: R1999Config) throws {
        try FileManager.default.createDirectory(
            at: paths.supportDirectory,
            withIntermediateDirectories: true
        )
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        let data = try encoder.encode(config)
        try data.write(to: configURL, options: .atomic)
    }

    /// Update only the cached binary scan offsets/UUID while keeping all user preferences intact.
    @discardableResult
    public func updateCachedScanInfo(from report: BinaryScanReport) throws -> R1999Config {
        var cfg = (try? load()) ?? .default
        cfg.cachedThresholdOffset = report.thresholdOffset
        cfg.cachedDesignOffset = report.designOffset
        cfg.cachedUnityUUID = report.unityUUID
        try save(cfg)
        return cfg
    }

    /// Read the most recent `shell-last-run.log` written by `shell.m`, if present.
    public func readLastShellLog() -> String? {
        guard FileManager.default.fileExists(atPath: logURL.path) else {
            return nil
        }
        return try? String(contentsOf: logURL, encoding: .utf8)
    }
}
