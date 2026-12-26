import Foundation

/// Manages PlayCover per-app settings plists, input control modes, launching, and process status.
public struct PlayCoverManager: Sendable {
    public let paths: R1999Paths
    private let runner = ProcessRunner()

    public init(paths: R1999Paths = .default) {
        self.paths = paths
    }

    public func settingsURL(for bundleId: String) -> URL {
        paths.playCoverSettingsURL(bundleId: bundleId)
    }

    public func settingsFileExists(for bundleId: String) -> Bool {
        FileManager.default.fileExists(atPath: settingsURL(for: bundleId).path)
    }

    /// Load PlayCover settings for `bundleId`. Returns `.recommendedNative` defaults if the plist does not exist yet.
    public func loadSettings(for bundleId: String) throws -> PlayCoverSettings {
        let url = settingsURL(for: bundleId)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .recommendedNative
        }
        let data = try Data(contentsOf: url)
        guard let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw R1999Error.invalidPlist("PlayCover 设置文件格式无效: \(url.path)")
        }
        return PlayCoverSettings.from(plistDictionary: dict)
    }

    /// Save PlayCover settings for `bundleId`, preserving all unknown keys already on disk,
    /// or creating a complete valid PlayCover 3.x `AppSettingsData` plist if none exists yet.
    public func saveSettings(_ settings: PlayCoverSettings, for bundleId: String) throws {
        let url = settingsURL(for: bundleId)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var baseDict: [String: Any]
        if FileManager.default.fileExists(atPath: url.path),
           let existingData = try? Data(contentsOf: url),
           let existingDict = try? PropertyListSerialization.propertyList(from: existingData, format: nil) as? [String: Any] {
            baseDict = existingDict
        } else {
            baseDict = PlayCoverSettings.defaultPlayCoverPlistDictionary(bundleId: bundleId)
        }

        let merged = settings.applying(to: baseDict)
        let outData = try PropertyListSerialization.data(fromPropertyList: merged, format: .xml, options: 0)
        try outData.write(to: url, options: .atomic)
    }

    /// Switch between native mouse/keyboard mode (recommended, fixes login input) and mapped keymapping mode.
    @discardableResult
    public func setControlMode(_ mode: PlayCoverControlMode, for bundleId: String) throws -> PlayCoverSettings {
        var settings = try loadSettings(for: bundleId)
        switch mode {
        case .native:
            settings.keymapping = false
            settings.noKMOnInput = true
            settings.enableScrollWheel = true
        case .mapped:
            settings.keymapping = true
        }
        try saveSettings(settings, for: bundleId)
        return settings
    }

    /// Update PlayCover window sizing / aspect mode (`resolution` + `resizableAspectRatioType`) while preserving unknown keys.
    @discardableResult
    public func setWindowMode(_ mode: PlayCoverWindowMode, for bundleId: String) throws -> PlayCoverSettings {
        var settings = try loadSettings(for: bundleId)
        settings.windowMode = mode
        try saveSettings(settings, for: bundleId)
        return settings
    }

    /// Toggle Apple's Metal Performance HUD overlay (`metalHUD`) in PlayCover App Settings.
    @discardableResult
    public func setMetalHUD(_ enabled: Bool, for bundleId: String) throws -> PlayCoverSettings {
        var settings = try loadSettings(for: bundleId)
        settings.metalHUD = enabled
        try saveSettings(settings, for: bundleId)
        return settings
    }

    /// Check whether a PlayCover game instance at `bundlePath` is currently running.
    public func isGameRunning(bundlePath: URL) -> Bool {
        let targetPrefix = bundlePath.standardizedFileURL.path
        guard let out = try? runner.run(
            executable: "/usr/bin/pgrep",
            arguments: ["-f", targetPrefix],
            streamOutput: false
        ) else {
            return false
        }
        let myPID = ProcessInfo.processInfo.processIdentifier
        let pids = out.stdout
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
            .filter { $0 != myPID }
        return !pids.isEmpty
    }

    /// Launch the PlayCover game bundle via `/usr/bin/open`.
    public func launchGame(at bundleURL: URL) throws {
        guard FileManager.default.fileExists(atPath: bundleURL.path) else {
            throw R1999Error.bundleNotFound(bundleURL.path)
        }
        try runner.runChecked(
            executable: "/usr/bin/open",
            arguments: [bundleURL.path],
            streamOutput: false
        )
    }

    /// Open PlayCover.app.
    public func openPlayCover(at playCoverURL: URL? = nil) throws {
        let detector = EnvironmentDetector(paths: paths)
        if let appURL = playCoverURL ?? detector.findPlayCoverApp() {
            try runner.runChecked(executable: "/usr/bin/open", arguments: [appURL.path], streamOutput: false)
        } else {
            try runner.runChecked(executable: "/usr/bin/open", arguments: ["-a", "PlayCover"], streamOutput: false)
        }
    }

    /// Reveal a file or bundle in Finder.
    public func revealInFinder(_ url: URL) throws {
        try runner.runChecked(executable: "/usr/bin/open", arguments: ["-R", url.path], streamOutput: false)
    }

    /// Open a directory in Finder (creating it if requested).
    public func openDirectory(_ url: URL, createIfMissing: Bool = false) throws {
        if createIfMissing {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        try runner.runChecked(executable: "/usr/bin/open", arguments: [url.path], streamOutput: false)
    }
}
