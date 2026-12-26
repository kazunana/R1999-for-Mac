import Darwin
import Foundation

/// Detects macOS hardware/OS capabilities, Xcode CLT, PlayCover, PlayTools,
/// App Store & PlayCover game installations, Finder shortcut, and disk space.
public struct EnvironmentDetector: Sendable {
    public let paths: R1999Paths
    private let runner = ProcessRunner()

    public init(paths: R1999Paths = .default) {
        self.paths = paths
    }

    /// Perform a full environment scan for the preferred game server (defaulting to CN, falling back to any known server).
    public func detect(preferredServer: GameServer = .cn) -> EnvironmentSnapshot {
        let arch = Self.currentArchitecture()
        let isArm64 = Self.isAppleSiliconMachine()
        let osVer = ProcessInfo.processInfo.operatingSystemVersion
        let osVerStr = "\(osVer.majorVersion).\(osVer.minorVersion).\(osVer.patchVersion)"

        let (hasCLT, cltPath) = detectXcodeCLT()
        let playCoverApp = findPlayCoverApp()
        let playToolsDir = findPlayToolsDirectory(playCoverAppURL: playCoverApp)
        let appStoreGame = findAppStoreGame(preferredServer: preferredServer)
        let playCoverGame = findPlayCoverGame(preferredServer: preferredServer)

        let activeBundleId = playCoverGame?.bundleId ?? appStoreGame?.bundleId ?? preferredServer.bundleId
        let shortcutMgr = ShortcutManager(paths: paths)
        let shortcutStatus = shortcutMgr.status(for: playCoverGame?.bundlePath)

        let freeSpace = Self.availableDiskSpaceBytes(at: paths.homeDirectory)
        let pcMgr = PlayCoverManager(paths: paths)
        let running = playCoverGame.map {
            pcMgr.isGameRunning(bundlePath: $0.bundlePath)
        } ?? false
        let settingsExist = pcMgr.settingsFileExists(for: activeBundleId)

        return EnvironmentSnapshot(
            isAppleSilicon: isArm64,
            architecture: arch,
            macOSVersionString: osVerStr,
            macOSMajorVersion: osVer.majorVersion,
            hasXcodeCLT: hasCLT,
            xcodeCLTPath: cltPath,
            playCoverAppURL: playCoverApp,
            playToolsDirectoryURL: playToolsDir,
            appStoreGame: appStoreGame,
            playCoverGame: playCoverGame,
            shortcutStatus: shortcutStatus,
            freeDiskSpaceBytes: freeSpace,
            isGameRunning: running,
            playCoverSettingsExist: settingsExist
        )
    }

    /// Trigger the system Xcode Command Line Tools installer dialog (`xcode-select --install`).
    public func triggerXcodeCLTInstall() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        process.arguments = ["--install"]
        try process.run()
    }

    // MARK: - Architecture & Disk

    public static func currentArchitecture() -> String {
        var sysinfo = utsname()
        uname(&sysinfo)
        return withUnsafePointer(to: &sysinfo.machine) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { cstr in
                String(cString: cstr)
            }
        }
    }

    public static func isAppleSiliconMachine() -> Bool {
        if currentArchitecture() == "arm64" {
            return true
        }
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 {
            return value == 1
        }
        return false
    }

    public static func availableDiskSpaceBytes(at url: URL) -> UInt64 {
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return UInt64(important)
        }
        if let regular = values?.volumeAvailableCapacity, regular > 0 {
            return UInt64(regular)
        }
        return 0
    }

    // MARK: - Toolchain & PlayCover

    public func detectXcodeCLT() -> (installed: Bool, path: String?) {
        guard let selectOut = try? runner.run(
            executable: "/usr/bin/xcode-select",
            arguments: ["-p"],
            streamOutput: false
        ), selectOut.succeeded else {
            return (false, nil)
        }

        let devPath = selectOut.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !devPath.isEmpty, FileManager.default.fileExists(atPath: devPath) else {
            return (false, nil)
        }

        let hasClang = (try? runner.run(executable: "/usr/bin/xcrun", arguments: ["--find", "clang"], streamOutput: false))?.succeeded ?? false
        let hasOtool = (try? runner.run(executable: "/usr/bin/xcrun", arguments: ["--find", "otool"], streamOutput: false))?.succeeded ?? false
        let hasCodesign = FileManager.default.isExecutableFile(atPath: "/usr/bin/codesign")

        return (hasClang && hasOtool && hasCodesign, devPath)
    }

    public func findPlayCoverApp() -> URL? {
        let candidates = [
            paths.applicationsDirectory.appendingPathComponent("PlayCover.app", isDirectory: true),
            paths.userApplicationsDirectory.appendingPathComponent("PlayCover.app", isDirectory: true)
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/Info.plist").path) }
    }

    /// Locate a directory containing `PlayTools.framework/PlayTools` in priority order:
    /// 1. `~/Library/Frameworks`
    /// 2. `<PlayCover.app>/Contents/Frameworks`
    /// 3. `/Applications/PlayCover.app/Contents/Frameworks`
    /// 4. `~/Applications/PlayCover.app/Contents/Frameworks`
    public func findPlayToolsDirectory(playCoverAppURL: URL? = nil) -> URL? {
        var dirs: [URL] = [paths.userFrameworksDirectory]
        if let pcApp = playCoverAppURL {
            dirs.append(pcApp.appendingPathComponent("Contents/Frameworks", isDirectory: true))
        }
        dirs.append(paths.applicationsDirectory.appendingPathComponent("PlayCover.app/Contents/Frameworks", isDirectory: true))
        dirs.append(paths.userApplicationsDirectory.appendingPathComponent("PlayCover.app/Contents/Frameworks", isDirectory: true))

        var seen = Set<String>()
        for dir in dirs {
            let stdPath = dir.standardizedFileURL.path
            guard seen.insert(stdPath).inserted else { continue }
            let binary = dir.appendingPathComponent("PlayTools.framework/PlayTools")
            if FileManager.default.fileExists(atPath: binary.path) {
                return dir
            }
        }
        return nil
    }

    // MARK: - Game Bundle Discovery

    /// Locate an App Store wrapped Reverse: 1999 bundle.
    /// Searches direct known names AND scans `/Applications/*.app/Wrapper/*.app/Info.plist`
    /// and `~/Applications/*.app/Wrapper/*.app/Info.plist` by bundleId so localized names never fail.
    public func findAppStoreGame(preferredServer: GameServer = .cn) -> GameBundleInfo? {
        let fm = FileManager.default
        let searchRoots = [paths.applicationsDirectory, paths.userApplicationsDirectory]

        // 1. Direct fast-path candidates
        let quickNames = [
            "1999.app",
            "重返未来：1999.app",
            "Reverse: 1999.app",
            "Reverse1999.app",
            "リバース：1999.app"
        ]

        var matchedBundles: [GameBundleInfo] = []
        var visitedPaths = Set<String>()

        func consider(_ appURL: URL) {
            let key = appURL.standardizedFileURL.path
            guard visitedPaths.insert(key).inserted else { return }
            guard let info = Self.parseGameBundle(at: appURL), !info.isPlayCoverFlattened else { return }
            if info.bundleId == preferredServer.bundleId || GameServer.isKnownGameBundleID(info.bundleId) {
                matchedBundles.append(info)
            }
        }

        for root in searchRoots {
            for name in quickNames {
                let candidate = root.appendingPathComponent(name, isDirectory: true)
                if fm.fileExists(atPath: candidate.path) {
                    consider(candidate)
                }
            }
        }

        // Return early if preferred server already matched
        if let exact = matchedBundles.first(where: { $0.bundleId == preferredServer.bundleId }) {
            return exact
        }

        // 2. Full scan of /Applications/*.app and ~/Applications/*.app for any iOS Wrapper bundle matching bundleId
        for root in searchRoots {
            guard let items = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for item in items where item.pathExtension == "app" {
                let wrapperDir = item.appendingPathComponent("Wrapper", isDirectory: true)
                guard fm.fileExists(atPath: wrapperDir.path) else { continue }
                consider(item)
            }
        }

        return matchedBundles.first(where: { $0.bundleId == preferredServer.bundleId })
            ?? matchedBundles.first
    }

    /// Locate a PlayCover flattened Reverse: 1999 installation.
    public func findPlayCoverGame(preferredServer: GameServer = .cn) -> GameBundleInfo? {
        let fm = FileManager.default
        let preferredURL = paths.playCoverAppURL(bundleId: preferredServer.bundleId)
        if let info = Self.parseGameBundle(at: preferredURL), info.isPlayCoverFlattened {
            return info
        }

        // Fallback: check other known server bundle IDs and scan PlayCover Applications directory
        for server in GameServer.standardCases {
            let url = paths.playCoverAppURL(bundleId: server.bundleId)
            if let info = Self.parseGameBundle(at: url), info.isPlayCoverFlattened {
                return info
            }
        }

        guard let items = try? fm.contentsOfDirectory(
            at: paths.playCoverApplicationsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        for item in items where item.pathExtension == "app" {
            if let info = Self.parseGameBundle(at: item),
               info.isPlayCoverFlattened,
               GameServer.isKnownGameBundleID(info.bundleId) {
                return info
            }
        }
        return nil
    }

    /// Parse metadata from either an outer App Store wrapped `.app`, an inner `Wrapper/*.app`,
    /// or a PlayCover flattened `.app`. Returns `nil` if the path does not look like a valid Unity game bundle.
    public static func parseGameBundle(at url: URL) -> GameBundleInfo? {
        let fm = FileManager.default
        let stdURL = url.standardizedFileURL

        let innerBundleURL: URL
        let outerAppURL: URL
        let isFlattened: Bool

        let wrapperDir = stdURL.appendingPathComponent("Wrapper", isDirectory: true)
        if fm.fileExists(atPath: wrapperDir.path) {
            // App Store wrapped layout: <outer>.app/Wrapper/<inner>.app
            guard let contents = try? fm.contentsOfDirectory(
                at: wrapperDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ), let foundInner = contents.first(where: {
                $0.pathExtension == "app" && fm.fileExists(atPath: $0.appendingPathComponent("Info.plist").path)
            }) else {
                return nil
            }
            innerBundleURL = foundInner
            outerAppURL = stdURL
            isFlattened = false
        } else if fm.fileExists(atPath: stdURL.appendingPathComponent("Info.plist").path) {
            innerBundleURL = stdURL
            let parent = stdURL.deletingLastPathComponent()
            if parent.lastPathComponent == "Wrapper" {
                outerAppURL = parent.deletingLastPathComponent()
                isFlattened = false
            } else {
                outerAppURL = stdURL
                isFlattened = true
            }
        } else {
            return nil
        }

        let infoPlistURL = innerBundleURL.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleId = plist["CFBundleIdentifier"] as? String,
              !bundleId.isEmpty else {
            return nil
        }

        let displayName = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? innerBundleURL.deletingPathExtension().lastPathComponent
        let shortVersion = (plist["CFBundleShortVersionString"] as? String) ?? "unknown"
        let buildVersion = (plist["CFBundleVersion"] as? String) ?? "unknown"
        let executableName = (plist["CFBundleExecutable"] as? String) ?? "1999"

        let iconPath = findBestIcon(in: innerBundleURL)

        return GameBundleInfo(
            bundleId: bundleId,
            displayName: displayName,
            shortVersion: shortVersion,
            buildVersion: buildVersion,
            executableName: executableName,
            bundlePath: innerBundleURL,
            outerAppPath: outerAppURL,
            iconPath: iconPath,
            isPlayCoverFlattened: isFlattened
        )
    }

    /// Find the highest-resolution PNG AppIcon inside a bundle (used at runtime by UI).
    public static func findBestIcon(in bundleURL: URL) -> URL? {
        let fm = FileManager.default
        let preferredNames = [
            "AppIcon76x76@2x~ipad.png",
            "AppIcon83.5x83.5@2x~ipad.png",
            "AppIcon60x60@3x.png",
            "AppIcon60x60@2x.png",
            "AppIcon76x76~ipad.png"
        ]
        for name in preferredNames {
            let candidate = bundleURL.appendingPathComponent(name)
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        guard let items = try? fm.contentsOfDirectory(
            at: bundleURL,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        let iconCandidates = items.filter {
            $0.pathExtension.lowercased() == "png" && $0.lastPathComponent.hasPrefix("AppIcon")
        }
        return iconCandidates.max { lhs, rhs in
            let lSize = (try? lhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let rSize = (try? rhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return lSize < rSize
        }
    }
}
