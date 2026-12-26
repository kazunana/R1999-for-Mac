import Foundation

/// Reads and writes `config.plist` (shared 1-to-1 with `shell/shell.m`) across both the host
/// `~/Library/Application Support/R1999Mac/` directory and the PlayCover game sandbox container
/// `~/Library/Containers/<bundleId>/Data/Library/Application Support/R1999Mac/`, and locates
/// the newest `shell-last-run.log`.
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

    /// Load `R1999Config` from disk (preferring host `config.plist`, falling back to sandbox container if only that exists).
    public func load(bundleId: String? = GameServer.cn.bundleId) throws -> R1999Config {
        let fm = FileManager.default
        let candidateURL: URL
        if fm.fileExists(atPath: configURL.path) {
            candidateURL = configURL
        } else if let bundleId,
                  !bundleId.isEmpty,
                  fm.fileExists(atPath: paths.containerConfigPlistURL(bundleId: bundleId).path) {
            candidateURL = paths.containerConfigPlistURL(bundleId: bundleId)
        } else {
            return .default
        }
        let data = try Data(contentsOf: candidateURL)
        let decoder = PropertyListDecoder()
        return try decoder.decode(R1999Config.self, from: data)
    }

    /// Encode `R1999Config` as XML property list data compatible with `shell.m`.
    public static func encodePlistData(_ config: R1999Config) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        return try encoder.encode(config)
    }

    /// Load the bundled `r1999-config.plist` embedded inside a deployed PlayCover `.app` bundle, if present.
    public func loadBundledConfig(from appBundleURL: URL) -> R1999Config? {
        let url = appBundleURL.appendingPathComponent(GameDeployer.bundledConfigFilename)
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? PropertyListDecoder().decode(R1999Config.self, from: data)
    }

    /// Atomically persist `R1999Config` as an XML property list to:
    /// 1. Host `~/Library/Application Support/R1999Mac/config.plist` (required, throws on failure)
    /// 2. Active game sandbox container `~/Library/Containers/<bundleId>/Data/Library/Application Support/R1999Mac/config.plist`
    ///    (best-effort `try?` so macOS 27 TCC container restrictions never fail saving).
    public func save(_ config: R1999Config, bundleId: String? = GameServer.cn.bundleId) throws {
        let fm = FileManager.default
        let data = try Self.encodePlistData(config)

        // 1. Host support directory
        try fm.createDirectory(at: paths.supportDirectory, withIntermediateDirectories: true)
        try data.write(to: configURL, options: .atomic)

        // 2. Active sandbox container (best-effort; macOS 27 TCC may deny writes to another app's container)
        var syncedBundleIds = Set<String>()
        if let bundleId, !bundleId.isEmpty {
            let containerDir = paths.containerSupportDirectory(bundleId: bundleId)
            try? fm.createDirectory(at: containerDir, withIntermediateDirectories: true)
            try? data.write(to: paths.containerConfigPlistURL(bundleId: bundleId), options: .atomic)
            syncedBundleIds.insert(bundleId)
        }

        // 3. Also best-effort sync any other existing standard-server containers
        for server in GameServer.standardCases {
            let id = server.bundleId
            guard !syncedBundleIds.contains(id) else { continue }
            let containerDataDir = paths.containerDataDirectory(bundleId: id)
            if fm.fileExists(atPath: containerDataDir.path) {
                let supportDir = paths.containerSupportDirectory(bundleId: id)
                try? fm.createDirectory(at: supportDir, withIntermediateDirectories: true)
                try? data.write(to: paths.containerConfigPlistURL(bundleId: id), options: .atomic)
            }
        }
    }

    /// Update only the cached binary scan offsets/UUID while keeping all user preferences intact.
    @discardableResult
    public func updateCachedScanInfo(
        from report: BinaryScanReport,
        bundleId: String? = nil
    ) throws -> R1999Config {
        let resolvedBundleId = bundleId ?? report.scannedBundle?.bundleId ?? GameServer.cn.bundleId
        var cfg = (try? load(bundleId: resolvedBundleId)) ?? .default
        cfg.cachedThresholdOffset = report.thresholdOffset
        cfg.cachedDesignOffset = report.designOffset
        cfg.cachedUnityUUID = report.unityUUID
        try save(cfg, bundleId: resolvedBundleId)
        return cfg
    }

    /// Return the URL of the most recently modified `shell-last-run.log` across sandbox container(s) and host.
    public func latestShellLogURL(bundleId: String? = GameServer.cn.bundleId) -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        var seen = Set<String>()

        func add(_ url: URL) {
            let key = url.standardizedFileURL.path
            guard seen.insert(key).inserted, fm.fileExists(atPath: key) else { return }
            candidates.append(url)
        }

        if let bundleId, !bundleId.isEmpty {
            add(paths.containerShellLastRunLogURL(bundleId: bundleId))
        }
        for server in GameServer.standardCases {
            add(paths.containerShellLastRunLogURL(bundleId: server.bundleId))
        }
        add(paths.shellLastRunLogURL)

        return candidates.max { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lDate < rDate
        }
    }

    /// Read the most recent `shell-last-run.log` written by `shell.m` (checking both sandbox container and host).
    public func readLastShellLog(bundleId: String? = GameServer.cn.bundleId) -> String? {
        guard let url = latestShellLogURL(bundleId: bundleId) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
