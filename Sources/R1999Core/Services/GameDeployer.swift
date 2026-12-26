import Darwin
import Foundation

/// Atomically stages, injects AKInterface, signs, verifies, and swaps the custom launcher shell
/// into a PlayCover-imported game bundle, plus provides comprehensive post-deploy verification.
public struct GameDeployer: Sendable {
    public let paths: R1999Paths
    private let runner = ProcessRunner()
    private let scanner = SignatureScanner()
    private let inspector = MachOInspector()

    public init(paths: R1999Paths = .default) {
        self.paths = paths
    }

    /// Deploy a compiled shell binary into a PlayCover-flattened `.app` bundle using APFS clonefile
    /// staging (`cp -cRp`), ad-hoc signing with preserved entitlements, strict verification,
    /// and Darwin `renamex_np(..., RENAME_SWAP)` atomic replacement.
    public func deploy(
        playCoverApp: GameBundleInfo? = nil,
        preferredServer: GameServer = .cn,
        shellBinary: URL? = nil,
        shellSourcesDirectory: URL? = nil,
        playToolsDirectory: URL? = nil,
        configStore: ConfigStore? = nil,
        log: LogHandler? = nil
    ) throws -> DeployResult {
        let detector = EnvironmentDetector(paths: paths)
        let targetApp: GameBundleInfo
        if let playCoverApp {
            targetApp = playCoverApp
        } else if let found = detector.findPlayCoverGame(preferredServer: preferredServer) {
            targetApp = found
        } else {
            throw R1999Error.bundleNotFound("PlayCover 中未找到已导入的《重返未来：1999》，请先用 PlayCover 导入本机 IPA")
        }

        // Validate flattened PlayCover bundle structure
        guard targetApp.isPlayCoverFlattened else {
            throw R1999Error.verificationFailed("目标必须是 PlayCover 导入的拍平格式应用包，不可直接写入 App Store 原件")
        }
        let fm = FileManager.default
        let appURL = targetApp.bundlePath.standardizedFileURL
        guard !fm.fileExists(atPath: appURL.appendingPathComponent("Wrapper").path) else {
            throw R1999Error.verificationFailed("检测到 Wrapper 目录，拒绝写入非 PlayCover 包")
        }
        guard !targetApp.executableName.contains("/"),
              targetApp.executableName != ".",
              targetApp.executableName != "..",
              fm.fileExists(atPath: targetApp.mainExecutableURL.path) else {
            throw R1999Error.verificationFailed("目标应用包可执行文件异常: \(targetApp.executableName)")
        }

        // Refuse to deploy while game is running
        let pcMgr = PlayCoverManager(paths: paths)
        if pcMgr.isGameRunning(bundlePath: appURL) {
            throw R1999Error.gameCurrentlyRunning
        }

        // 1. Dynamic signature scan on PlayCover's UnityFramework
        log?(LogLine(level: .info, message: "正在扫描 PlayCover 游戏包 UnityFramework 特征码..."))
        let scanReport = try scanner.scan(bundle: targetApp)
        guard scanReport.isCompatible else {
            throw R1999Error.incompatibleBinary(
                "UnityFramework 特征码校验失败（state=\(scanReport.thresholdState.rawValue), hits=\(scanReport.matchCount)）"
            )
        }
        log?(LogLine(
            level: .success,
            message: "特征码命中: threshold=\(scanReport.thresholdOffsetHex ?? "-") design=\(scanReport.designOffsetHex ?? "-") UUID=\(scanReport.unityUUID ?? "-")"
        ))

        // 2. Build shell if not explicitly supplied
        let resolvedPlayToolsDir = playToolsDirectory ?? detector.findPlayToolsDirectory()
        let resolvedShellURL: URL
        if let shellBinary {
            guard fm.fileExists(atPath: shellBinary.path) else {
                throw R1999Error.binaryNotFound(shellBinary)
            }
            resolvedShellURL = shellBinary
        } else {
            let builder = ShellBuilder(paths: paths)
            let buildRes = try builder.build(
                sourcesDirectory: shellSourcesDirectory,
                executableName: targetApp.executableName,
                playToolsDirectory: resolvedPlayToolsDir,
                log: log
            )
            resolvedShellURL = buildRes.outputURL
        }

        // 3. Acquire exclusive non-blocking flock on parent directory
        let parentDir = appURL.deletingLastPathComponent()
        let dirFD = open(parentDir.path, O_RDONLY)
        guard dirFD >= 0 else {
            throw R1999Error.verificationFailed("无法打开目录进行加锁: \(parentDir.path)")
        }
        defer { close(dirFD) }

        if flock(dirFD, LOCK_EX | LOCK_NB) != 0 {
            throw R1999Error.deploymentLockBusy
        }
        defer { _ = flock(dirFD, LOCK_UN) }

        // 4. Create temporary staging directory on the same APFS volume
        let stageParent = parentDir.appendingPathComponent(".r1999-stage-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stageParent, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: stageParent)
        }

        let stagedAppURL = stageParent.appendingPathComponent(appURL.lastPathComponent, isDirectory: true)
        log?(LogLine(level: .info, message: "APFS 克隆暂存目录: \(stagedAppURL.lastPathComponent)"))
        try runner.runChecked(
            executable: "/bin/cp",
            arguments: ["-cRp", appURL.path, stagedAppURL.path],
            streamOutput: false,
            log: log
        )

        // 5. Ensure PlugIns/AKInterface.bundle exists inside staged bundle
        var injectedAK = false
        let stagedAKExec = stagedAppURL.appendingPathComponent("PlugIns/AKInterface.bundle/Contents/MacOS/AKInterface")
        if !fm.fileExists(atPath: stagedAKExec.path) {
            guard let ptDir = resolvedPlayToolsDir else {
                throw R1999Error.playToolsMissing("PlayCover 应用包缺少 AKInterface.bundle，且未找到 PlayTools.framework")
            }
            let akSource = ptDir.appendingPathComponent("PlayTools.framework/PlugIns/AKInterface.bundle", isDirectory: true)
            guard fm.fileExists(atPath: akSource.appendingPathComponent("Contents/MacOS/AKInterface").path) else {
                throw R1999Error.playToolsMissing("PlayTools 缺少 AKInterface.bundle，请在 PlayCover 中重新安装 PlayTools")
            }
            let akDest = stagedAppURL.appendingPathComponent("PlugIns/AKInterface.bundle", isDirectory: true)
            try fm.createDirectory(at: akDest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try runner.runChecked(
                executable: "/usr/bin/ditto",
                arguments: [akSource.path, akDest.path],
                streamOutput: false,
                log: log
            )
            injectedAK = true
            log?(LogLine(level: .success, message: "已补齐 PlugIns/AKInterface.bundle"))
        }

        // 6. Preserve existing entitlements
        var preservedEntitlements = false
        var signArgs = ["--force", "--sign", "-"]
        let entOut = try runner.run(
            executable: "/usr/bin/codesign",
            arguments: ["-d", "--entitlements", "-", "--xml", appURL.path],
            streamOutput: false
        )
        let entData = Data(entOut.stdout.utf8)
        if entOut.succeeded,
           !entData.isEmpty,
           (try? PropertyListSerialization.propertyList(from: entData, format: nil)) != nil {
            let entURL = stageParent.appendingPathComponent("entitlements.plist")
            try entData.write(to: entURL, options: .atomic)
            signArgs.append(contentsOf: ["--entitlements", entURL.path])
            preservedEntitlements = true
            log?(LogLine(level: .info, message: "已提取并保留原有 entitlements"))
        }

        // 7. Copy compiled shell into staged app
        let stagedExec = stagedAppURL.appendingPathComponent(targetApp.executableName)
        let tempExec = stagedAppURL.appendingPathComponent(".\(targetApp.executableName).new")
        if fm.fileExists(atPath: tempExec.path) {
            try fm.removeItem(at: tempExec)
        }
        try fm.copyItem(at: resolvedShellURL, to: tempExec)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempExec.path)
        _ = try fm.replaceItemAt(stagedExec, withItemAt: tempExec)

        // 8. Ad-hoc sign & strictly verify staged bundle
        signArgs.append(stagedAppURL.path)
        log?(LogLine(level: .info, message: "正在 ad-hoc 签名并严格校验..."))
        try runner.runChecked(
            executable: "/usr/bin/codesign",
            arguments: signArgs,
            log: log
        )
        try runner.runChecked(
            executable: "/usr/bin/codesign",
            arguments: ["--verify", "--strict", stagedAppURL.path],
            log: log
        )

        // 9. Atomic swap via Darwin renamex_np(..., RENAME_SWAP = 2)
        log?(LogLine(level: .info, message: "正在原子替换 PlayCover 应用包..."))
        let swapResult: Int32 = stagedAppURL.path.withCString { stageCStr in
            appURL.path.withCString { appCStr in
                Darwin.renamex_np(stageCStr, appCStr, UInt32(RENAME_SWAP))
            }
        }
        if swapResult != 0 {
            let err = errno
            let msg = String(cString: strerror(err))
            throw R1999Error.atomicSwapFailed(err, msg)
        }
        log?(LogLine(level: .success, message: "原子替换完成: \(appURL.path)"))

        // 10. Persist cached offsets & Unity UUID in ConfigStore so shell.m hits fast-path on launch
        let store = configStore ?? ConfigStore(paths: paths)
        _ = try? store.updateCachedScanInfo(from: scanReport)
        log?(LogLine(level: .success, message: "已将特征码偏移与 Unity UUID 缓存至 config.plist"))

        return DeployResult(
            bundle: targetApp,
            scanReport: scanReport,
            injectedAKInterface: injectedAK,
            preservedEntitlements: preservedEntitlements
        )
    }

    /// Run a comprehensive post-deployment health check on a PlayCover game installation.
    public func verify(
        playCoverApp: GameBundleInfo? = nil,
        preferredServer: GameServer = .cn,
        playToolsDirectory: URL? = nil
    ) throws -> DeployCheckResult {
        let detector = EnvironmentDetector(paths: paths)
        let targetApp: GameBundleInfo
        if let playCoverApp {
            targetApp = playCoverApp
        } else if let found = detector.findPlayCoverGame(preferredServer: preferredServer) {
            targetApp = found
        } else {
            throw R1999Error.bundleNotFound("PlayCover 中未找到已导入的《重返未来：1999》")
        }

        let fm = FileManager.default
        var checks: [DeployCheckItem] = []

        // 1. UnityFramework dynamic signature scan
        var scanReport: BinaryScanReport?
        do {
            let report = try scanner.scan(bundle: targetApp)
            scanReport = report
            if report.isCompatible {
                checks.append(DeployCheckItem(
                    id: "unity-signature",
                    title: "UnityFramework 特征码",
                    detail: "匹配成功 (\(report.thresholdState.rawValue), threshold=\(report.thresholdOffsetHex ?? "-"), design=\(report.designOffsetHex ?? "-"))",
                    status: .passed
                ))
            } else {
                checks.append(DeployCheckItem(
                    id: "unity-signature",
                    title: "UnityFramework 特征码",
                    detail: "不兼容 (state=\(report.thresholdState.rawValue), hits=\(report.matchCount))",
                    status: .failed
                ))
            }
        } catch {
            checks.append(DeployCheckItem(
                id: "unity-signature",
                title: "UnityFramework 特征码",
                detail: error.localizedDescription,
                status: .failed
            ))
        }

        // 2. Main executable Mach-O checks (platform=6, entryoff >= 0x1200, unencrypted)
        if let mainMachO = try? inspector.inspect(fileURL: targetApp.mainExecutableURL) {
            let platOK = mainMachO.primaryPlatform == MachOBuildVersion.platformMacCatalyst
            let entryOK = (mainMachO.entryOffset ?? 0) >= ShellBuilder.minimumEntryOffset
            let unencrypted = (mainMachO.primaryCryptID ?? 0) == 0

            if platOK && entryOK && unencrypted {
                let entryHex = mainMachO.entryOffset.map { String(format: "0x%llx", $0) } ?? "-"
                checks.append(DeployCheckItem(
                    id: "launcher-macho",
                    title: "启动壳 Mach-O 结构",
                    detail: "platform=6 (MACCATALYST), entryoff=\(entryHex) (>= 0x1200), 明文未加密",
                    status: .passed
                ))
            } else {
                let entryHex = mainMachO.entryOffset.map { String(format: "0x%llx", $0) } ?? "nil"
                checks.append(DeployCheckItem(
                    id: "launcher-macho",
                    title: "启动壳 Mach-O 结构",
                    detail: "platform=\(mainMachO.primaryPlatform.map(String.init) ?? "nil"), entryoff=\(entryHex), cryptid=\(mainMachO.primaryCryptID.map(String.init) ?? "0") — 请重新执行部署",
                    status: .failed
                ))
            }
        } else {
            checks.append(DeployCheckItem(
                id: "launcher-macho",
                title: "启动壳 Mach-O 结构",
                detail: "无法解析主可执行文件 \(targetApp.mainExecutableURL.path)",
                status: .failed
            ))
        }

        // 3. PlayTools check
        let ptDir = playToolsDirectory ?? detector.findPlayToolsDirectory()
        if let ptDir {
            checks.append(DeployCheckItem(
                id: "playtools",
                title: "PlayTools.framework",
                detail: ptDir.appendingPathComponent("PlayTools.framework").path,
                status: .passed
            ))
        } else {
            checks.append(DeployCheckItem(
                id: "playtools",
                title: "PlayTools.framework",
                detail: "未找到 PlayTools.framework，鼠标点击可能失效",
                status: .failed
            ))
        }

        // 4. AKInterface.bundle check
        let akPath = targetApp.bundlePath.appendingPathComponent("PlugIns/AKInterface.bundle/Contents/MacOS/AKInterface")
        if fm.fileExists(atPath: akPath.path) {
            checks.append(DeployCheckItem(
                id: "akinterface",
                title: "AKInterface 输入插件",
                detail: "已就绪",
                status: .passed
            ))
        } else {
            checks.append(DeployCheckItem(
                id: "akinterface",
                title: "AKInterface 输入插件",
                detail: "缺少 PlugIns/AKInterface.bundle，重新部署可自动补齐",
                status: .failed
            ))
        }

        // 5. Strict codesign verification
        let csOut = try? runner.run(
            executable: "/usr/bin/codesign",
            arguments: ["--verify", "--strict", targetApp.bundlePath.path],
            streamOutput: false
        )
        if let csOut, csOut.succeeded {
            checks.append(DeployCheckItem(
                id: "codesign",
                title: "代码签名校验",
                detail: "codesign --verify --strict 通过",
                status: .passed
            ))
        } else {
            let reason = csOut?.stderr.trimmingCharacters(in: .whitespacesAndNewlines) ?? "未知错误"
            checks.append(DeployCheckItem(
                id: "codesign",
                title: "代码签名校验",
                detail: "签名无效: \(reason)",
                status: .failed
            ))
        }

        // 6. Info.plist ProMotion keys check (informational / warning)
        if let data = try? Data(contentsOf: targetApp.infoPlistURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            let phoneKey = (plist["CADisableMinimumFrameDurationOnPhone"] as? Bool) ?? false
            let mainKey = (plist["CADisableMinimumFrameDuration"] as? Bool) ?? false
            checks.append(DeployCheckItem(
                id: "info-plist",
                title: "Info.plist 帧率键",
                detail: "CADisableMinimumFrameDurationOnPhone=\(phoneKey), CADisableMinimumFrameDuration=\(mainKey)",
                status: (phoneKey && mainKey) ? .passed : .warning
            ))
        }

        return DeployCheckResult(
            bundle: targetApp,
            scanReport: scanReport,
            checks: checks
        )
    }
}
