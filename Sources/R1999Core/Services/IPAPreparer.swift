import Foundation

/// Builds a local PlayCover-importable `.ipa` directly from the user's installed App Store copy.
/// Never modifies the original App Store application bundle.
public struct IPAPreparer: Sendable {
    public let paths: R1999Paths
    private let runner = ProcessRunner()
    private let scanner = SignatureScanner()

    public init(paths: R1999Paths = .default) {
        self.paths = paths
    }

    /// Build a local import IPA from an App Store wrapped bundle (for ANY version where dynamic signature scanning succeeds).
    public func prepareLocalIPA(
        sourceBundle: GameBundleInfo? = nil,
        preferredServer: GameServer = .cn,
        outputIPAURL: URL? = nil,
        shellSourcesDirectory: URL? = nil,
        revealInFinder: Bool = true,
        log: LogHandler? = nil
    ) throws -> IPAPrepareResult {
        let detector = EnvironmentDetector(paths: paths)
        let resolvedSource: GameBundleInfo
        if let sourceBundle {
            resolvedSource = sourceBundle
        } else if let detected = detector.findAppStoreGame(preferredServer: preferredServer) {
            resolvedSource = detected
        } else {
            throw R1999Error.bundleNotFound("请先在 Mac App Store 安装 iPad 版《重返未来：1999》")
        }

        log?(LogLine(level: .info, message: "读取 App Store 原件（只读）: \(resolvedSource.bundlePath.path)"))
        log?(LogLine(level: .info, message: "版本: \(resolvedSource.displayName) \(resolvedSource.versionSummary) [\(resolvedSource.bundleId)]"))

        // 1. Dynamic signature verification (works for any compatible version, no build hardcode!)
        let scanReport = try scanner.scan(bundle: resolvedSource)
        guard scanReport.isCompatible else {
            throw R1999Error.incompatibleBinary(
                "未能在 \(resolvedSource.versionSummary) 的 UnityFramework 中唯一定位 WHRateThreshold（state=\(scanReport.thresholdState.rawValue), hits=\(scanReport.matchCount)）"
            )
        }
        log?(LogLine(
            level: .success,
            message: "动态特征码验证通过: threshold=\(scanReport.thresholdOffsetHex ?? "-") design=\(scanReport.designOffsetHex ?? "-") (verified=\(scanReport.designVerified))"
        ))

        // 2. Compile launcher shell
        let builder = ShellBuilder(paths: paths)
        let shellBuild = try builder.build(
            sourcesDirectory: shellSourcesDirectory,
            executableName: resolvedSource.executableName,
            log: log
        )

        // 3. Prepare staging directory (isolated temp dir inside buildCacheDirectory)
        let fm = FileManager.default
        try fm.createDirectory(at: paths.buildCacheDirectory, withIntermediateDirectories: true)

        let workDir = paths.buildCacheDirectory.appendingPathComponent(".prepare-\(UUID().uuidString)", isDirectory: true)
        let payloadDir = workDir.appendingPathComponent("Payload", isDirectory: true)
        let stagedAppName = resolvedSource.bundlePath.lastPathComponent
        let stagedAppURL = payloadDir.appendingPathComponent(stagedAppName, isDirectory: true)

        try fm.createDirectory(at: payloadDir, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: workDir)
        }

        // 4. Copy App Store inner bundle: try APFS clonefile CoW (`cp -cRp`, <0.5s) first,
        // falling back to `ditto` on cross-volume or unsupported filesystems.
        log?(LogLine(level: .info, message: "正在克隆应用副本（不会修改原 App Store 应用）..."))
        let cloneOut = try runner.run(
            executable: "/bin/cp",
            arguments: ["-cRp", resolvedSource.bundlePath.path, stagedAppURL.path],
            streamOutput: false
        )
        if cloneOut.succeeded {
            log?(LogLine(level: .success, message: "APFS 克隆副本完成（cp -cRp）"))
        } else {
            try? fm.removeItem(at: stagedAppURL)
            log?(LogLine(level: .info, message: "APFS 克隆不可用，回退使用 ditto 复制副本..."))
            try runner.runChecked(
                executable: "/usr/bin/ditto",
                arguments: [resolvedSource.bundlePath.path, stagedAppURL.path],
                streamOutput: false,
                log: log
            )
            log?(LogLine(level: .success, message: "应用副本复制完成（ditto）"))
        }

        // 5. Replace main executable with compiled shell
        let stagedExecURL = stagedAppURL.appendingPathComponent(resolvedSource.executableName)
        let tempExecURL = stagedAppURL.appendingPathComponent(".\(resolvedSource.executableName).new")
        if fm.fileExists(atPath: tempExecURL.path) {
            try fm.removeItem(at: tempExecURL)
        }
        try fm.copyItem(at: shellBuild.outputURL, to: tempExecURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempExecURL.path)
        _ = try fm.replaceItemAt(stagedExecURL, withItemAt: tempExecURL)
        log?(LogLine(level: .success, message: "已替换副本主可执行文件为自定义启动壳"))

        // 6. Patch Info.plist (CADisableMinimumFrameDuration keys & iPad landscape orientations)
        try Self.patchInfoPlist(at: stagedAppURL.appendingPathComponent("Info.plist"), log: log)

        // 7. Remove iOS push notification extension (unused on macOS, avoids PlayCover signing errors)
        let tpnsPlugin = stagedAppURL.appendingPathComponent("PlugIns/Unity-TPNSExtension.appex", isDirectory: true)
        if fm.fileExists(atPath: tpnsPlugin.path) {
            try fm.removeItem(at: tpnsPlugin)
            log?(LogLine(level: .info, message: "已从副本移除无关扩展 PlugIns/Unity-TPNSExtension.appex"))
        }

        // 8. Package into .ipa using fast store-mode ZIP (`zip -0 -r -y -q`) with live progress polling.
        // Unity game assets are already compressed, so store mode (-0) cuts 3.6 GB packaging from ~90s to ~4-6s.
        let expectedBytes = max(Uninstaller.sizeOfItem(at: payloadDir), 1)
        let defaultName = "R1999-\(resolvedSource.server.shortTag)-v\(resolvedSource.shortVersion)-b\(resolvedSource.buildVersion)-local.ipa"
        let finalIPAURL = outputIPAURL ?? paths.buildCacheDirectory.appendingPathComponent(defaultName)
        try fm.createDirectory(at: finalIPAURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let stagedIPAURL = workDir.appendingPathComponent(finalIPAURL.lastPathComponent)
        log?(LogLine(
            level: .info,
            message: "正在快速打包本机导入 IPA（无损直存模式，约 \(Self.formatGB(expectedBytes))）: \(finalIPAURL.lastPathComponent) ..."
        ))

        try packagePayloadToIPA(
            workDir: workDir,
            stagedIPAURL: stagedIPAURL,
            expectedBytes: expectedBytes,
            log: log
        )

        if fm.fileExists(atPath: finalIPAURL.path) {
            try fm.removeItem(at: finalIPAURL)
        }
        try fm.moveItem(at: stagedIPAURL, to: finalIPAURL)

        let attrs = try fm.attributesOfItem(atPath: finalIPAURL.path)
        let ipaSize = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        log?(LogLine(
            level: .success,
            message: "本机导入包已生成: \(finalIPAURL.path) (\(Self.formatGB(ipaSize)))"
        ))

        if revealInFinder {
            let pcMgr = PlayCoverManager(paths: paths)
            try? pcMgr.revealInFinder(finalIPAURL)
        }

        return IPAPrepareResult(
            ipaURL: finalIPAURL,
            ipaSizeBytes: ipaSize,
            sourceBundle: resolvedSource,
            scanReport: scanReport,
            shellBuild: shellBuild
        )
    }

    /// Pack `Payload` inside `workDir` into `stagedIPAURL` using `/usr/bin/zip -0 -r -y -q`
    /// while polling written bytes every ~0.8s (tracking both `stagedIPAURL` and Info-ZIP's temporary `zi*` file).
    internal func packagePayloadToIPA(
        workDir: URL,
        stagedIPAURL: URL,
        expectedBytes: UInt64,
        pollIntervalMs: Int = 800,
        log: LogHandler? = nil
    ) throws {
        var timer: DispatchSourceTimer?
        if let log {
            let timerQueue = DispatchQueue(label: "com.kazunana.r1999mac.ipa-progress", qos: .utility)
            let source = DispatchSource.makeTimerSource(queue: timerQueue)
            let lastReported = LockedUInt64(0)
            source.schedule(
                deadline: .now() + .milliseconds(pollIntervalMs),
                repeating: .milliseconds(pollIntervalMs)
            )
            source.setEventHandler {
                let written = Self.currentZipOutputBytes(in: workDir, targetIPA: stagedIPAURL)
                guard written > 0 else { return }
                let prev = lastReported.get()
                guard written != prev else { return }
                lastReported.set(written)

                let pct = min(99, Int((Double(written) / Double(max(expectedBytes, 1))) * 100.0))
                log(LogLine(
                    level: .info,
                    message: "打包进度: \(Self.formatGB(written)) / \(Self.formatGB(expectedBytes)) (\(pct)%)"
                ))
            }
            source.resume()
            timer = source
        }

        defer {
            timer?.cancel()
        }

        try runner.runChecked(
            executable: "/usr/bin/zip",
            arguments: ["-0", "-r", "-y", "-q", stagedIPAURL.path, "Payload"],
            currentDirectory: workDir,
            streamOutput: false,
            log: log
        )
    }

    /// Inspect the live byte size being written by `/usr/bin/zip` inside `workDir`.
    /// Info-ZIP writes to a temporary `ziXXXXXX` file in the destination directory and renames it on completion.
    internal static func currentZipOutputBytes(in workDir: URL, targetIPA: URL) -> UInt64 {
        let fm = FileManager.default
        var maxBytes: UInt64 = 0

        if let attrs = try? fm.attributesOfItem(atPath: targetIPA.path),
           let size = (attrs[.size] as? NSNumber)?.uint64Value {
            maxBytes = max(maxBytes, size)
        }

        if let entries = try? fm.contentsOfDirectory(
            at: workDir,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        ) {
            for entry in entries where entry.lastPathComponent.hasPrefix("zi") {
                if let vals = try? entry.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                   vals.isRegularFile == true,
                   let size = vals.fileSize,
                   size > 0 {
                    maxBytes = max(maxBytes, UInt64(size))
                }
            }
        }

        return maxBytes
    }

    internal static func formatGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 0.1 {
            return String(format: "%.2f GB", gb)
        }
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.1f MB", mb)
    }

    /// Patch Info.plist inside a staged copy (enables ProMotion frame rate keys and iPad landscape orientations).
    public static func patchInfoPlist(at plistURL: URL, log: LogHandler? = nil) throws {
        let rawData = try Data(contentsOf: plistURL)
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard var dict = try PropertyListSerialization.propertyList(
            from: rawData,
            options: .mutableContainersAndLeaves,
            format: &format
        ) as? [String: Any] else {
            throw R1999Error.invalidPlist("无法解析 \(plistURL.path)")
        }

        dict["CADisableMinimumFrameDurationOnPhone"] = true
        dict["CADisableMinimumFrameDuration"] = true

        let ipadKey = "UISupportedInterfaceOrientations~ipad"
        let requiredOrientations = [
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight"
        ]
        if var existing = dict[ipadKey] as? [String], !existing.isEmpty {
            for orient in requiredOrientations where !existing.contains(orient) {
                existing.append(orient)
            }
            dict[ipadKey] = existing
        }

        let outFormat: PropertyListSerialization.PropertyListFormat = (format == .binary) ? .binary : .xml
        let outData = try PropertyListSerialization.data(fromPropertyList: dict, format: outFormat, options: 0)
        try outData.write(to: plistURL, options: .atomic)
        log?(LogLine(level: .success, message: "已更新副本 Info.plist（ProMotion 键与横屏方向）"))
    }
}

private final class LockedUInt64: @unchecked Sendable {
    private let lock = NSLock()
    private var value: UInt64

    init(_ initial: UInt64) {
        self.value = initial
    }

    func get() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: UInt64) {
        lock.lock()
        value = newValue
        lock.unlock()
    }
}
