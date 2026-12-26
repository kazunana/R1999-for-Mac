import Foundation

/// Structured log line emitted by build/prepare/deploy operations.
public struct LogLine: Sendable, Hashable, Identifiable {
    public enum Level: String, Sendable, Hashable, Codable {
        case info
        case success
        case warning
        case error
        case command
    }

    public let id: UUID
    public let timestamp: Date
    public let level: Level
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), level: Level = .info, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }
}

/// Callback type for streaming log output from long-running operations.
public typealias LogHandler = @Sendable (LogLine) -> Void

/// Metadata describing an installed Reverse: 1999 bundle (either App Store wrapped or PlayCover flattened).
public struct GameBundleInfo: Sendable, Hashable, Codable {
    public let bundleId: String
    public let displayName: String
    public let shortVersion: String
    public let buildVersion: String
    public let executableName: String
    /// Path to the inner `.app` containing `Info.plist` and `Frameworks/`.
    public let bundlePath: URL
    /// Outer `.app` path (for App Store wrapped bundles, e.g. `/Applications/1999.app`; equals `bundlePath` when flattened).
    public let outerAppPath: URL
    /// Best-effort local AppIcon PNG path inside the bundle (for runtime UI display).
    public let iconPath: URL?
    /// `true` when installed in PlayCover's flattened layout; `false` when App Store `Wrapper/*.app`.
    public let isPlayCoverFlattened: Bool

    public init(
        bundleId: String,
        displayName: String,
        shortVersion: String,
        buildVersion: String,
        executableName: String = "1999",
        bundlePath: URL,
        outerAppPath: URL? = nil,
        iconPath: URL? = nil,
        isPlayCoverFlattened: Bool
    ) {
        self.bundleId = bundleId
        self.displayName = displayName
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
        self.executableName = executableName
        self.bundlePath = bundlePath
        self.outerAppPath = outerAppPath ?? bundlePath
        self.iconPath = iconPath
        self.isPlayCoverFlattened = isPlayCoverFlattened
    }

    public var server: GameServer {
        GameServer.from(bundleId: bundleId)
    }

    public var versionSummary: String {
        "v\(shortVersion) (build \(buildVersion))"
    }

    public var mainExecutableURL: URL {
        bundlePath.appendingPathComponent(executableName)
    }

    public var unityFrameworkURL: URL {
        bundlePath
            .appendingPathComponent("Frameworks", isDirectory: true)
            .appendingPathComponent("UnityFramework.framework", isDirectory: true)
            .appendingPathComponent("UnityFramework")
    }

    public var infoPlistURL: URL {
        bundlePath.appendingPathComponent("Info.plist")
    }
}

/// Finder `/Applications` shortcut status.
public enum ShortcutStatus: Sendable, Hashable {
    case installed(shortcutPath: URL, targetPath: URL)
    case notInstalled(shortcutPath: URL)
    case broken(shortcutPath: URL, targetPath: URL)
    case conflict(shortcutPath: URL, existingPath: String)

    public var isInstalled: Bool {
        if case .installed = self { return true }
        return false
    }
}

/// Snapshot of the local macOS environment and installation state.
public struct EnvironmentSnapshot: Sendable, Hashable {
    public let isAppleSilicon: Bool
    public let architecture: String
    public let macOSVersionString: String
    public let macOSMajorVersion: Int
    public let hasXcodeCLT: Bool
    public let xcodeCLTPath: String?
    public let playCoverAppURL: URL?
    public let playToolsDirectoryURL: URL?
    public let appStoreGame: GameBundleInfo?
    public let playCoverGame: GameBundleInfo?
    public let shortcutStatus: ShortcutStatus
    public let freeDiskSpaceBytes: UInt64
    public let isGameRunning: Bool
    public let playCoverSettingsExist: Bool
    public let detectedAt: Date

    public init(
        isAppleSilicon: Bool,
        architecture: String,
        macOSVersionString: String,
        macOSMajorVersion: Int,
        hasXcodeCLT: Bool,
        xcodeCLTPath: String?,
        playCoverAppURL: URL?,
        playToolsDirectoryURL: URL?,
        appStoreGame: GameBundleInfo?,
        playCoverGame: GameBundleInfo?,
        shortcutStatus: ShortcutStatus,
        freeDiskSpaceBytes: UInt64,
        isGameRunning: Bool,
        playCoverSettingsExist: Bool,
        detectedAt: Date = Date()
    ) {
        self.isAppleSilicon = isAppleSilicon
        self.architecture = architecture
        self.macOSVersionString = macOSVersionString
        self.macOSMajorVersion = macOSMajorVersion
        self.hasXcodeCLT = hasXcodeCLT
        self.xcodeCLTPath = xcodeCLTPath
        self.playCoverAppURL = playCoverAppURL
        self.playToolsDirectoryURL = playToolsDirectoryURL
        self.appStoreGame = appStoreGame
        self.playCoverGame = playCoverGame
        self.shortcutStatus = shortcutStatus
        self.freeDiskSpaceBytes = freeDiskSpaceBytes
        self.isGameRunning = isGameRunning
        self.playCoverSettingsExist = playCoverSettingsExist
        self.detectedAt = detectedAt
    }

    public var hasPlayCover: Bool { playCoverAppURL != nil }
    public var hasPlayTools: Bool { playToolsDirectoryURL != nil }
    public var activeGame: GameBundleInfo? { playCoverGame ?? appStoreGame }

    public var freeDiskSpaceGB: Double {
        Double(freeDiskSpaceBytes) / 1_073_741_824.0
    }
}

/// Result of scanning a `UnityFramework` binary (or full game bundle) for dynamic patch signatures.
public struct BinaryScanReport: Sendable, Hashable, Codable {
    public enum ThresholdState: String, Sendable, Hashable, Codable {
        /// Original unpatched instruction (`movk wRd, #0x3c23, lsl #16` -> 0.01f).
        case original
        /// Already patched instruction (`movk wRd, #0x3f40, lsl #16` -> 0.7537f).
        case patched
        /// Signature not found in executable sections.
        case notFound
        /// Multiple signature matches found — refused for safety.
        case ambiguous
    }

    public enum MatchStrategy: String, Sendable, Hashable, Codable {
        case exactW9
        case registerAgnostic
        case none
    }

    public let binaryPath: URL
    public let fileSizeBytes: UInt64
    public let unityUUID: String?
    public let unityCryptID: UInt32?
    public let mainExecCryptID: UInt32?
    public let mainExecPlatform: UInt32?
    public let mainExecEntryOffset: UInt64?
    public let thresholdState: ThresholdState
    public let matchStrategy: MatchStrategy
    public let matchCount: Int
    /// File offset of the `movk` instruction (sequence start + 4).
    public let thresholdOffset: UInt64?
    /// Matched ARM64 register index (e.g. 9 for `w9`).
    public let matchedRegister: UInt32?
    /// Section name containing the matched sequence (e.g. `il2cpp` or `__text`).
    public let matchedSection: String?
    /// File offset of the DesignWidth/DesignHeight float pair decoded from preceding ADRP + LDR D0.
    public let designOffset: UInt64?
    public let designWidth: Float?
    public let designHeight: Float?
    public let designVerified: Bool
    /// `true` when the decoded DesignWidth/DesignHeight match the unpatched 1920×1080 default.
    public let designIsOriginal: Bool
    public let scannedBundle: GameBundleInfo?

    public init(
        binaryPath: URL,
        fileSizeBytes: UInt64,
        unityUUID: String?,
        unityCryptID: UInt32?,
        mainExecCryptID: UInt32? = nil,
        mainExecPlatform: UInt32? = nil,
        mainExecEntryOffset: UInt64? = nil,
        thresholdState: ThresholdState,
        matchStrategy: MatchStrategy,
        matchCount: Int,
        thresholdOffset: UInt64?,
        matchedRegister: UInt32?,
        matchedSection: String?,
        designOffset: UInt64?,
        designWidth: Float?,
        designHeight: Float?,
        designVerified: Bool,
        designIsOriginal: Bool? = nil,
        scannedBundle: GameBundleInfo? = nil
    ) {
        self.binaryPath = binaryPath
        self.fileSizeBytes = fileSizeBytes
        self.unityUUID = unityUUID
        self.unityCryptID = unityCryptID
        self.mainExecCryptID = mainExecCryptID
        self.mainExecPlatform = mainExecPlatform
        self.mainExecEntryOffset = mainExecEntryOffset
        self.thresholdState = thresholdState
        self.matchStrategy = matchStrategy
        self.matchCount = matchCount
        self.thresholdOffset = thresholdOffset
        self.matchedRegister = matchedRegister
        self.matchedSection = matchedSection
        self.designOffset = designOffset
        self.designWidth = designWidth
        self.designHeight = designHeight
        self.designVerified = designVerified
        if let designIsOriginal {
            self.designIsOriginal = designIsOriginal
        } else if let dw = designWidth, let dh = designHeight {
            self.designIsOriginal = (1900.0...1940.0).contains(dw) && (1060.0...1100.0).contains(dh)
        } else {
            self.designIsOriginal = false
        }
        self.scannedBundle = scannedBundle
    }

    public var isCompatible: Bool {
        (thresholdState == .original || thresholdState == .patched) && thresholdOffset != nil
    }

    public var thresholdOffsetHex: String? {
        thresholdOffset.map { String(format: "0x%llx", $0) }
    }

    public var designOffsetHex: String? {
        designOffset.map { String(format: "0x%llx", $0) }
    }
}

/// Individual check item inside a `DeployCheckResult`.
public struct DeployCheckItem: Sendable, Hashable, Identifiable {
    public enum Status: String, Sendable, Hashable {
        case passed
        case warning
        case failed
    }

    public let id: String
    public let title: String
    public let detail: String
    public let status: Status

    public init(id: String, title: String, detail: String, status: Status) {
        self.id = id
        self.title = title
        self.detail = detail
        self.status = status
    }
}

/// Verification report for a deployed PlayCover installation.
public struct DeployCheckResult: Sendable, Hashable {
    public let bundle: GameBundleInfo
    public let scanReport: BinaryScanReport?
    public let checks: [DeployCheckItem]
    public let isHealthy: Bool
    public let checkedAt: Date

    public init(
        bundle: GameBundleInfo,
        scanReport: BinaryScanReport?,
        checks: [DeployCheckItem],
        checkedAt: Date = Date()
    ) {
        self.bundle = bundle
        self.scanReport = scanReport
        self.checks = checks
        self.isHealthy = checks.allSatisfy { $0.status != .failed }
        self.checkedAt = checkedAt
    }
}

/// Result returned by `ShellBuilder.build(...)`.
public struct ShellBuildResult: Sendable, Hashable {
    public let outputURL: URL
    public let fileSizeBytes: UInt64
    public let entryOffset: UInt64
    public let platform: UInt32
    public let linkedPlayTools: Bool
    public let playToolsDirectory: URL?
    public let sourcesDirectory: URL

    public init(
        outputURL: URL,
        fileSizeBytes: UInt64,
        entryOffset: UInt64,
        platform: UInt32,
        linkedPlayTools: Bool,
        playToolsDirectory: URL?,
        sourcesDirectory: URL
    ) {
        self.outputURL = outputURL
        self.fileSizeBytes = fileSizeBytes
        self.entryOffset = entryOffset
        self.platform = platform
        self.linkedPlayTools = linkedPlayTools
        self.playToolsDirectory = playToolsDirectory
        self.sourcesDirectory = sourcesDirectory
    }
}

/// Result returned by `IPAPreparer.prepareLocalIPA(...)`.
public struct IPAPrepareResult: Sendable, Hashable {
    public let ipaURL: URL
    public let ipaSizeBytes: UInt64
    public let sourceBundle: GameBundleInfo
    public let scanReport: BinaryScanReport
    public let shellBuild: ShellBuildResult

    public init(
        ipaURL: URL,
        ipaSizeBytes: UInt64,
        sourceBundle: GameBundleInfo,
        scanReport: BinaryScanReport,
        shellBuild: ShellBuildResult
    ) {
        self.ipaURL = ipaURL
        self.ipaSizeBytes = ipaSizeBytes
        self.sourceBundle = sourceBundle
        self.scanReport = scanReport
        self.shellBuild = shellBuild
    }
}

/// Result returned by `GameDeployer.deploy(...)`.
public struct DeployResult: Sendable, Hashable {
    public let bundle: GameBundleInfo
    public let scanReport: BinaryScanReport
    public let injectedAKInterface: Bool
    public let preservedEntitlements: Bool
    public let patchedThresholdOnDisk: Bool
    public let patchedDesignOnDisk: Bool
    public let deployedAt: Date

    public init(
        bundle: GameBundleInfo,
        scanReport: BinaryScanReport,
        injectedAKInterface: Bool,
        preservedEntitlements: Bool,
        patchedThresholdOnDisk: Bool = false,
        patchedDesignOnDisk: Bool = false,
        deployedAt: Date = Date()
    ) {
        self.bundle = bundle
        self.scanReport = scanReport
        self.injectedAKInterface = injectedAKInterface
        self.preservedEntitlements = preservedEntitlements
        self.patchedThresholdOnDisk = patchedThresholdOnDisk
        self.patchedDesignOnDisk = patchedDesignOnDisk
        self.deployedAt = deployedAt
    }
}

/// Inspectable cleanup item for the safe Trash-based uninstaller.
public struct CleanupItem: Sendable, Hashable, Identifiable {
    public enum Category: String, Sendable, Hashable, Codable {
        case finderShortcut
        case buildCacheAndIPA
        case configAndLogs
        case documentsGameFiles
    }

    public let id: String
    public let category: Category
    public let title: String
    public let description: String
    public let paths: [URL]
    public let sizeBytes: UInt64
    public let exists: Bool
    public let isRecommendedDefault: Bool

    public init(
        id: String,
        category: Category,
        title: String,
        description: String,
        paths: [URL],
        sizeBytes: UInt64,
        exists: Bool,
        isRecommendedDefault: Bool
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.description = description
        self.paths = paths
        self.sizeBytes = sizeBytes
        self.exists = exists
        self.isRecommendedDefault = isRecommendedDefault
    }
}

/// Unified domain error type for `R1999Core`.
public enum R1999Error: LocalizedError, Sendable {
    case invalidMachO(String)
    case binaryNotFound(URL)
    case bundleNotFound(String)
    case incompatibleBinary(String)
    case shellSourcesNotFound
    case toolchainMissing(String)
    case playToolsMissing(String)
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case verificationFailed(String)
    case deploymentLockBusy
    case atomicSwapFailed(Int32, String)
    case shortcutConflict(String)
    case invalidPlist(String)
    case insufficientDiskSpace(requiredBytes: UInt64, availableBytes: UInt64)
    case gameCurrentlyRunning

    public var errorDescription: String? {
        switch self {
        case .invalidMachO(let detail):
            return "Mach-O 解析失败：\(detail)"
        case .binaryNotFound(let url):
            return "找不到目标二进制文件：\(url.path)"
        case .bundleNotFound(let detail):
            return "未找到游戏应用包：\(detail)"
        case .incompatibleBinary(let detail):
            return "游戏二进制特征码不兼容：\(detail)"
        case .shellSourcesNotFound:
            return "未找到启动壳源码（shell/entry.s 与 shell/shell.m）"
        case .toolchainMissing(let detail):
            return "缺少 Xcode Command Line Tools：\(detail)"
        case .playToolsMissing(let detail):
            return "缺少 PlayTools 组件：\(detail)"
        case .commandFailed(let command, let exitCode, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "命令执行失败（exit \(exitCode)）：\(command)"
            }
            return "命令执行失败（exit \(exitCode)）：\(command)\n\(trimmed)"
        case .verificationFailed(let detail):
            return "校验失败：\(detail)"
        case .deploymentLockBusy:
            return "另一个部署任务正在进行中，请稍后再试"
        case .atomicSwapFailed(let code, let message):
            return "原子替换应用包失败（errno \(code)）：\(message)"
        case .shortcutConflict(let detail):
            return "快捷方式冲突：\(detail)"
        case .invalidPlist(let detail):
            return "Plist 读写失败：\(detail)"
        case .insufficientDiskSpace(let required, let available):
            let reqGB = String(format: "%.1f", Double(required) / 1_073_741_824.0)
            let availGB = String(format: "%.1f", Double(available) / 1_073_741_824.0)
            return "磁盘可用空间不足（需要约 \(reqGB) GB，当前剩余 \(availGB) GB）"
        case .gameCurrentlyRunning:
            return "检测到游戏正在运行，请先完全退出游戏后再继续"
        }
    }
}
